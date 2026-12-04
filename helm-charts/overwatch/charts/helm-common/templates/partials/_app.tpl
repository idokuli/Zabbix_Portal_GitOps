{{/*
helm-common.app - the multi-app dispatcher. Renders every resource for
ONE app's flat values slice, in a single call: builds the synthetic
context internally (see Concepts -> Multiple apps, one release) and calls
whichever helm-common.* templates that app's own <resource>.enabled flags
turn on. ConfigMap/Secret/TLS Secret/PVC have no enabled flag - they're
always called, and safely render nothing if their list is empty or absent.

Usage (in a real, non-underscore template file in the consuming chart):
  {{- range .Values.apps }}
  {{ include "helm-common.app" (dict "root" $ "app" (index $.Values .)) }}
  {{- end }}

Also called automatically, zero-template-file, from helm-common's own
render.yaml for every entry under a top-level `apps:` key:
  {{- range $name, $app := .Values.apps }}
  {{ include "helm-common.app" (dict "root" $ "name" $name "app" $app) }}
  {{- end }}
`name`, when passed, auto-derives `nameOverride` from that key unless
the app's own spec sets one explicitly - same convenience
helm-common.component gives components:. Omitting `name` keeps the
original behavior: nameOverride is required on the app's own spec, or
it falls back to .Chart.Name (helm-common's own name, almost never what
you want - see the label caveat in Concepts -> How it renders).

`app.enabled`, when explicitly set to `false`, skips the WHOLE app -
every resource type's own <resource>.enabled flag still gates that
resource individually when the app itself isn't disabled. This is
opt-in and additive: omitting `enabled` entirely renders exactly as
before (governed purely by each resource's own enabled flag), so
existing callers see no change. Setting every app in a shared
values.yaml to enabled: false by default, then flipping ON exactly one
app's enabled: true per ArgoCD Application (e.g. via a Helm parameter:
`apps.<name>.enabled=true`), is what makes "one shared chart,
one release per app" work with a single override per Application
instead of one per resource type - see Concepts -> Multiple apps, one
release.

Also checks root.Values.sharedResources.{configMaps,secrets,persistence}
for any entry whose `usedBy` list contains this app's own `name` (only
meaningful when `name` is passed - the zero-template-file path), and
appends a create:false reference to this app's own
configMaps/secrets/persistence automatically - identical mechanism to
_component.tpl's own usedBy wiring, see _sharedresource.tpl. This is
what lets an app declared under `apps:` mount a ConfigMap/Secret/PVC
shared with instances declared under `components:` (or other `apps:`
entries) - `usedBy` doesn't care which pattern named the instances it
lists.

Unlike every other helm-common.* template, this one is called more than
once per file whenever you loop over multiple apps - so, unlike them, it
prefixes each resource it renders with its own "---" instead of relying
on Helm's automatic separation between template *files* (which only
happens once per file, not once per include call within one). Empty
results (e.g. no configMaps set) are skipped entirely rather than left as
stray empty documents.

Only ONE of deployment/statefulset/job/cronjob and ONE of
autoscaling/keda should be enabled per app - same rule as a single-app
chart (see Concepts -> Shared pod spec / HPA vs KEDA). Enabling more than
one workload type per app still renders correctly, it's just almost
certainly not what you meant.
*/}}
{{- define "helm-common.app" -}}
{{- $root := .root -}}
{{- $name := .name -}}
{{- $app := .app | default dict -}}
{{- if ne $app.enabled false -}}
{{- if $name }}
{{- if not $app.nameOverride }}
{{- $app = merge (dict "nameOverride" $name) $app -}}
{{- end }}
{{- end }}
{{- $sharedRoot := ($root.Values.sharedResources | default dict) -}}
{{- $sharedConfigMaps := ($sharedRoot.configMaps | default dict) -}}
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
{{- $_ := set $app "configMaps" (concat ($app.configMaps | default list) $extraConfigMaps) -}}
{{- end }}
{{- $sharedSecrets := ($sharedRoot.secrets | default dict) -}}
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
{{- $_ := set $app "secrets" (concat ($app.secrets | default list) $extraSecrets) -}}
{{- end }}
{{- $sharedPersistence := ($sharedRoot.persistence | default dict) -}}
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
{{- $_ := set $app "persistence" (concat ($app.persistence | default list) $extraPersistence) -}}
{{- end }}
{{- $ctx := dict "Values" $app "Release" $root.Release "Chart" $root.Chart "Capabilities" $root.Capabilities -}}
{{- $deployment := $app.deployment | default dict -}}
{{- $statefulset := $app.statefulset | default dict -}}
{{- $job := $app.job | default dict -}}
{{- $cronjob := $app.cronjob | default dict -}}
{{- $service := $app.service | default dict -}}
{{- $route := $app.route | default dict -}}
{{- $ingress := $app.ingress | default dict -}}
{{- $autoscaling := $app.autoscaling | default dict -}}
{{- $keda := $app.keda | default dict -}}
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
{{- if $deployment.enabled }}
---
{{ include "helm-common.deployment" $ctx }}
{{- end }}
{{- if $statefulset.enabled }}
---
{{ include "helm-common.statefulset" $ctx }}
{{- end }}
{{- if $job.enabled }}
---
{{ include "helm-common.job" $ctx }}
{{- end }}
{{- if $cronjob.enabled }}
---
{{ include "helm-common.cronjob" $ctx }}
{{- end }}
{{- if $service.enabled }}
---
{{ include "helm-common.service" $ctx }}
{{- end }}
{{- if $route.enabled }}
---
{{ include "helm-common.route" $ctx }}
{{- end }}
{{- if $ingress.enabled }}
---
{{ include "helm-common.ingress" $ctx }}
{{- end }}
{{- if $autoscaling.enabled }}
---
{{ include "helm-common.hpa" $ctx }}
{{- end }}
{{- if $keda.enabled }}
---
{{ include "helm-common.keda" $ctx }}
{{- end }}
{{- end -}}
{{- end -}}
