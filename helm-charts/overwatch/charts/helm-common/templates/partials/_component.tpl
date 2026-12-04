{{/*
helm-common.component - the resource-first multi-app dispatcher. Renders
ONE named instance of ONE resource type (e.g. the Deployment named
"backend"), from a values shape organized by resource type first and
instance name second, rather than by app first:

  components:
    workloads:
      deployment:
        backend: {enabled: true, image: {...}, replicaCount: 2, ...}
    networking:
      service:
        backend: {enabled: true, ports: [...]}

Usage (in a real, non-underscore template file in the consuming chart):
  {{- range $category, $types := .Values.components }}
  {{- range $type, $instances := $types }}
  {{- range $name, $spec := $instances }}
  {{ include "helm-common.component" (dict "root" $ "type" $type "name" $name "spec" $spec) }}
  {{- end }}
  {{- end }}
  {{- end }}

`root` is the calling template's own context ($). `type` is the resource
type key (must be one of deployment/statefulset/job/cronjob/service/
route/ingress/hpa/keda - the category key above it, e.g. "workloads", is
purely an organizational label and never inspected). `name` is the
instance's own key (e.g. "backend"). `spec` is that instance's flat
values block - the shared pod-spec fields (image, env, resources,
probes, configMaps, secrets, tlsSecrets, persistence, ...) alongside
that resource type's own fields (replicaCount, ports, host, ...) and
`enabled`, all at the SAME level, since "deployment"/"service"/etc is
already consumed as the type key one level up.

nameOverride is set automatically from `name` unless the spec sets its
own - see Concepts -> Multiple apps, one release. This is also what
correlates instances across types: a Service and an HPA both named
"backend" resolve to the same helm-common.fullname as a Deployment named
"backend", so their selectors/scaleTargetRef line up without you wiring
that by hand.

For deployment/statefulset/job/cronjob instances specifically, this also
renders any ConfigMap/Secret/TLS Secret/PVC declared in that instance's
own configMaps/secrets/tlsSecrets/persistence lists - same as a
single-app chart, just reached through this dispatcher instead of a
separate wrapper file per resource.

A deployment/statefulset instance also checks for a same-named sibling
under components.autoscaling.hpa - if one exists and is enabled, its
own rendered spec.replicas is omitted so the HPA fully owns replica
count (same reasoning as a single-app chart - see Concepts -> Shared pod
spec). Without this check every instance would render as its own
isolated context with no way to know a sibling HPA exists at all.

Known limitation: helm-common.hpa itself still auto-detects Deployment
vs StatefulSet by reading a sibling .statefulset.enabled - that sibling
doesn't exist in an HPA instance's own isolated context here. Set
autoscaling.targetKind explicitly (under the hpa/keda instance's own
spec) whenever you're scaling a StatefulSet through this pattern.

The same-name correlation above is a convention, not a requirement -
override it explicitly per instance when a Service/Route/Ingress/HPA/
KEDA needs to connect to a workload or Service that ISN'T named (or
fullnameOverride'd) the same as it. Four opt-in fields, all resolved
here (never seen by the underlying helm-common.* template) by looking
up the referenced instance's own spec and computing ITS actual
rendered name via helm-common.instanceFullname:
  - service.targetWorkload: a deployment/statefulset instance name -
    overrides this Service's own selector (and its own
    app.kubernetes.io/name label) to match that workload's pods,
    instead of this Service's own instance name.
  - route.targetService / ingress.targetService: a service instance
    name - overrides which Service the Route/Ingress backend points
    at, instead of assuming it's this Route/Ingress's own fullname.
  - autoscaling.targetName (hpa) / keda.targetName: a deployment/
    statefulset instance name - overrides scaleTargetRef.name,
    instead of assuming it's this HPA/KEDA's own fullname.
All four fall back to the previous same-name-assumed behavior when
unset, so nothing existing changes unless you opt in.

A deployment/statefulset/job/cronjob instance also checks
root.Values.sharedResources.{configMaps,secrets,persistence} - a map
keyed by name, same shape as components, NOT a list - for any entry
whose `usedBy` list contains this instance's own name, and appends a
create:false reference to that instance's own
configMaps/secrets/persistence list automatically - see
_sharedresource.tpl. This is what lets several instances mount the same
ConfigMap/Secret/PVC by just listing their name once, on the shared
resource's own `usedBy`, instead of each instance hand-writing its own
create:false + existingXName reference. The injected reference's own
existingConfigMapName/existingSecretName/existingClaim uses whatever
the shared resource's own spec sets explicitly, falling back to
"<Release.Name>-<key>" only when unset - required for create:false
shared resources whose real name doesn't follow that convention (an
externally-provisioned ConfigMap, for instance).
*/}}
{{- define "helm-common.component" -}}
{{- $root := .root -}}
{{- $type := .type -}}
{{- $name := .name -}}
{{- $spec := .spec | default dict -}}
{{- if $spec.enabled -}}
{{- /* opensearch.enabled: this workload gets its own Data Prepper (_dataprepper.tpl) and its URL */ -}}
{{- $dataPrepper := dict -}}
{{- if and (has $type (list "deployment" "statefulset" "job" "cronjob")) ($spec.opensearch | default dict).enabled -}}
{{- $dataPrepper = include "helm-common.dataPrepper.config" (dict "root" $root "name" $name "spec" $spec) | fromYaml -}}
{{- $urlVar := $dataPrepper.urlEnvName -}}
{{- $env := $spec.env | default list -}}
{{- $hasUrl := false -}}
{{- range $env }}{{- if eq .name $urlVar }}{{- $hasUrl = true -}}{{- end }}{{- end -}}
{{- if not $hasUrl -}}
{{- $env = append $env (dict "name" $urlVar "value" (printf "http://%s:2021/log/ingest" $dataPrepper.resourceName)) -}}
{{- $spec = merge (dict "env" $env) $spec -}}
{{- end -}}
{{- if ($dataPrepper.otelCollector | default dict).enabled -}}
{{- /* point the app's OpenTelemetry SDK at its collector; a variable the workload sets itself wins */ -}}
{{- $env = $spec.env | default list -}}
{{- $set := dict -}}
{{- range $env }}{{- $_ := set $set .name true -}}{{- end -}}
{{- range $pair := list
      (list "OTEL_EXPORTER_OTLP_ENDPOINT" (printf "http://%s:4318" $dataPrepper.collectorName))
      (list "OTEL_EXPORTER_OTLP_PROTOCOL" "http/protobuf")
      (list "OTEL_SERVICE_NAME" $dataPrepper.logName)
      (list "OTEL_TRACES_EXPORTER" "otlp")
      (list "OTEL_METRICS_EXPORTER" "none")
      (list "OTEL_LOGS_EXPORTER" "none") -}}
{{- if not (hasKey $set (index $pair 0)) -}}
{{- $env = append $env (dict "name" (index $pair 0) "value" (index $pair 1)) -}}
{{- end -}}
{{- end -}}
{{- $spec = merge (dict "env" $env) (omit $spec "env") -}}
{{- end -}}
{{- end -}}
{{- $ownFieldsByType := dict
      "deployment" (list "replicaCount" "strategy" "revisionHistoryLimit" "annotations")
      "statefulset" (list "replicaCount" "serviceName" "podManagementPolicy" "updateStrategy" "volumeClaimTemplates" "annotations")
      "job" (list "completions" "parallelism" "backoffLimit" "activeDeadlineSeconds" "ttlSecondsAfterFinished" "annotations")
      "cronjob" (list "schedule" "concurrencyPolicy" "suspend" "startingDeadlineSeconds" "successfulJobsHistoryLimit" "failedJobsHistoryLimit" "completions" "parallelism" "backoffLimit" "activeDeadlineSeconds" "ttlSecondsAfterFinished" "annotations")
      "service" (list "type" "ports" "labels" "annotations" "targetWorkload")
      "route" (list "host" "path" "wildcardPolicy" "port" "tls" "annotations" "targetService")
      "ingress" (list "className" "annotations" "labels" "hosts" "tls" "targetService")
      "hpa" (list "targetKind" "minReplicas" "maxReplicas" "targetCPUUtilizationPercentage" "targetMemoryUtilizationPercentage" "metrics" "behavior" "annotations" "targetName")
      "keda" (list "targetKind" "pollingInterval" "cooldownPeriod" "minReplicaCount" "maxReplicaCount" "idleReplicaCount" "fallback" "advanced" "triggers" "annotations" "targetName")
      -}}
{{- $ownFields := get $ownFieldsByType $type -}}
{{- $own := dict -}}
{{- range $ownFields }}
{{- if hasKey $spec . }}
{{- $_ := set $own . (index $spec .) -}}
{{- end }}
{{- end }}
{{- $resolvedSelectorName := "" -}}
{{- if eq $type "service" }}
{{- if $own.targetWorkload }}
{{- $workloadsRoot0 := ($root.Values.components.workloads | default dict) -}}
{{- $depInstances0 := ($workloadsRoot0.deployment | default dict) -}}
{{- $stsInstances0 := ($workloadsRoot0.statefulset | default dict) -}}
{{- $targetWorkloadSpec := dict -}}
{{- if hasKey $depInstances0 $own.targetWorkload }}{{- $targetWorkloadSpec = index $depInstances0 $own.targetWorkload -}}
{{- else if hasKey $stsInstances0 $own.targetWorkload }}{{- $targetWorkloadSpec = index $stsInstances0 $own.targetWorkload -}}
{{- end }}
{{- $resolvedSelectorName = default $own.targetWorkload $targetWorkloadSpec.nameOverride -}}
{{- $_ := unset $own "targetWorkload" -}}
{{- end }}
{{- end }}
{{- if has $type (list "route" "ingress") }}
{{- if $own.targetService }}
{{- $networkingRoot := ($root.Values.components.networking | default dict) -}}
{{- $svcInstances := ($networkingRoot.service | default dict) -}}
{{- $svcSpec := index $svcInstances $own.targetService | default dict -}}
{{- $_ := set $own "targetService" (include "helm-common.instanceFullname" (dict "root" $root "name" $own.targetService "spec" $svcSpec)) -}}
{{- end }}
{{- end }}
{{- if has $type (list "hpa" "keda") }}
{{- if $own.targetName }}
{{- $workloadsRoot := ($root.Values.components.workloads | default dict) -}}
{{- $depInstances := ($workloadsRoot.deployment | default dict) -}}
{{- $stsInstances := ($workloadsRoot.statefulset | default dict) -}}
{{- $targetSpec := dict -}}
{{- if hasKey $depInstances $own.targetName }}{{- $targetSpec = index $depInstances $own.targetName -}}
{{- else if hasKey $stsInstances $own.targetName }}{{- $targetSpec = index $stsInstances $own.targetName -}}
{{- end }}
{{- $_ := set $own "targetName" (include "helm-common.instanceFullname" (dict "root" $root "name" $own.targetName "spec" $targetSpec)) -}}
{{- end }}
{{- end }}
{{- $flat := merge (dict) $spec -}}
{{- $_ := unset $flat "enabled" -}}
{{- $_ := unset $flat "opensearch" -}}
{{- $_ := unset $flat "nameOverride" -}}
{{- $_ := unset $flat "fullnameOverride" -}}
{{- $_ := unset $flat "commonLabels" -}}
{{- $_ := unset $flat "commonAnnotations" -}}
{{- range $ownFields }}
{{- $_ := unset $flat . -}}
{{- end }}
{{- $valuesKey := $type -}}
{{- if eq $type "hpa" }}{{- $valuesKey = "autoscaling" -}}{{- end -}}
{{- $values := merge $flat (dict $valuesKey $own) -}}
{{- if has $type (list "deployment" "statefulset") }}
{{- $componentsRoot := $root.Values.components | default dict -}}
{{- $autoscalingBranch := $componentsRoot.autoscaling | default dict -}}
{{- $hpaSiblings := $autoscalingBranch.hpa | default dict -}}
{{- $sibling := index $hpaSiblings $name | default dict -}}
{{- if $sibling.enabled }}
{{- $_ := set $values "autoscaling" (dict "enabled" true) -}}
{{- end }}
{{- end }}
{{- $effectiveNameOverride := default $name $resolvedSelectorName -}}
{{- if $spec.nameOverride }}{{- $effectiveNameOverride = $spec.nameOverride -}}{{- end }}
{{- $_ := set $values "nameOverride" $effectiveNameOverride -}}
{{- if $spec.fullnameOverride }}{{- $_ := set $values "fullnameOverride" $spec.fullnameOverride -}}{{- end }}
{{- if $spec.commonLabels }}{{- $_ := set $values "commonLabels" $spec.commonLabels -}}{{- end }}
{{- if $spec.commonAnnotations }}{{- $_ := set $values "commonAnnotations" $spec.commonAnnotations -}}{{- end }}
{{- if and (has $type (list "deployment" "statefulset")) (not $values.containerPorts) }}
{{- $derivedPorts := list -}}
{{- range $catName, $catTypes := ($root.Values.components | default dict) }}
{{- range $svcName, $svcSpec := (($catTypes | default dict).service | default dict) }}
{{- $svcSpec = $svcSpec | default dict -}}
{{- if $svcSpec.enabled }}
{{- $matches := false -}}
{{- if $svcSpec.targetWorkload }}
{{- if eq $svcSpec.targetWorkload $name }}{{- $matches = true -}}{{- end }}
{{- else if eq (default $svcName $svcSpec.nameOverride) $effectiveNameOverride }}
{{- $matches = true -}}
{{- end }}
{{- if $matches }}{{- $derivedPorts = concat $derivedPorts ($svcSpec.ports | default list) -}}{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- if $derivedPorts }}
{{- $_ := set $values "containerPorts" (include "helm-common.derivedContainerPorts" $derivedPorts | fromYamlArray) -}}
{{- end }}
{{- end }}
{{- if has $type (list "deployment" "statefulset" "job" "cronjob") }}
{{- $sharedRoot := $root.Values.sharedResources | default dict -}}
{{- $sharedConfigMaps := $sharedRoot.configMaps | default dict -}}
{{- $extraConfigMaps := list -}}
{{- range $cmName, $cmSpec := $sharedConfigMaps }}
{{- if has $name ($cmSpec.usedBy | default list) }}
{{- $cmExisting := $cmSpec.existingConfigMapName | default $cmSpec.fullnameOverride | default (printf "%s-%s" $root.Release.Name $cmName) -}}
{{- $ref := merge (dict "name" $cmName "existingConfigMapName" $cmExisting) $cmSpec -}}
{{- $_ := set $ref "create" false -}}
{{- $_ := unset $ref "usedBy" -}}
{{- $extraConfigMaps = append $extraConfigMaps $ref -}}
{{- end }}
{{- end }}
{{- if $extraConfigMaps }}
{{- $_ := set $values "configMaps" (concat ($values.configMaps | default list) $extraConfigMaps) -}}
{{- end }}
{{- $sharedSecrets := $sharedRoot.secrets | default dict -}}
{{- $extraSecrets := list -}}
{{- range $sName, $sSpec := $sharedSecrets }}
{{- if has $name ($sSpec.usedBy | default list) }}
{{- $sExisting := $sSpec.existingSecretName | default $sSpec.fullnameOverride | default (printf "%s-%s" $root.Release.Name $sName) -}}
{{- $ref := merge (dict "name" $sName "existingSecretName" $sExisting) $sSpec -}}
{{- $_ := set $ref "create" false -}}
{{- $_ := unset $ref "usedBy" -}}
{{- $extraSecrets = append $extraSecrets $ref -}}
{{- end }}
{{- end }}
{{- if $extraSecrets }}
{{- $_ := set $values "secrets" (concat ($values.secrets | default list) $extraSecrets) -}}
{{- end }}
{{- $sharedPersistence := $sharedRoot.persistence | default dict -}}
{{- $extraPersistence := list -}}
{{- range $pName, $pSpec := $sharedPersistence }}
{{- if has $name ($pSpec.usedBy | default list) }}
{{- $pExisting := $pSpec.existingClaim | default $pSpec.fullnameOverride | default (printf "%s-%s" $root.Release.Name $pName) -}}
{{- $ref := merge (dict "name" $pName "existingClaim" $pExisting) $pSpec -}}
{{- $_ := set $ref "create" false -}}
{{- $_ := unset $ref "usedBy" -}}
{{- $extraPersistence = append $extraPersistence $ref -}}
{{- end }}
{{- end }}
{{- if $extraPersistence }}
{{- $_ := set $values "persistence" (concat ($values.persistence | default list) $extraPersistence) -}}
{{- end }}
{{- end }}
{{- $ctx := dict "Values" $values "Release" $root.Release "Chart" $root.Chart "Capabilities" $root.Capabilities -}}
---
{{ include (printf "helm-common.%s" $type) $ctx }}
{{- if has $type (list "deployment" "statefulset" "job" "cronjob") }}
{{- $configmapOut := trim (include "helm-common.configmap" $ctx) -}}
{{- if $configmapOut }}
---
{{ $configmapOut }}
{{- end }}
{{- $secretOut := trim (include "helm-common.secret" $ctx) -}}
{{- if $secretOut }}
---
{{ $secretOut }}
{{- end }}
{{- $tlssecretOut := trim (include "helm-common.tlssecret" $ctx) -}}
{{- if $tlssecretOut }}
---
{{ $tlssecretOut }}
{{- end }}
{{- $pvcOut := trim (include "helm-common.pvc" $ctx) -}}
{{- if $pvcOut }}
---
{{ $pvcOut }}
{{- end }}
{{- end }}
{{- if $dataPrepper.resourceName }}
{{ include "helm-common.dataPrepper.resources" (dict "root" $root "c" $dataPrepper) }}
{{- end }}
{{- end -}}
{{- end -}}
