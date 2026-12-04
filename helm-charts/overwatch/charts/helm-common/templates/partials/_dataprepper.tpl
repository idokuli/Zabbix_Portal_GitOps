{{/*
One Data Prepper per workload.

A deployment / statefulset / job / cronjob under `components:` that sets `opensearch.enabled: true`
gets its own Data Prepper (Deployment, Service, config) and the env var DATA_PREPPER_URL.
The app POSTs a JSON array of events to that URL; the Data Prepper writes them to OpenSearch as
  <team>[-<environment>]-<name>-logs-stream          (dataStream: true)
  <team>[-<environment>]-<name><indexSuffix>         (dataStream: false)
The name is fixed in the pipeline, so the app cannot choose where its logs go.
With `podNameInIndex: true` the Data Prepper's own pod name follows <name>; an init container fills it in.
With `traces: true` it also takes OTLP traces over gRPC on port 21890, into the shared otel-v1-apm-* indices.
With `otelCollector.enabled: true` the workload also gets an OpenTelemetry Collector: the app sends traces
to it over OTLP/HTTP (4318) and it forwards them over OTLP/gRPC to the Data Prepper (turns `traces` on).
Logs do not go through the collector.

Settings: `opensearch:` (see values.yaml), overridden key by key by `<workload>.opensearch`.
Called by helm-common.component and templates/render.yaml.
*/}}

{{/* the merged settings of one workload, as YAML. (dict "root" $ "name" <instance> "spec" <spec>) */}}
{{- define "helm-common.dataPrepper.config" -}}
{{- $root := .root -}}
{{- $own := .spec.opensearch -}}
{{- $c := deepCopy ($root.Values.opensearch | default dict) -}}
{{- /* a workload's own login replaces the chart-wide one, whichever way each is written */ -}}
{{- if or $own.username $own.password }}{{- $_ := set $c "existingSecret" "" -}}{{- end -}}
{{- /* otelCollector (and its image) merge key by key, so a workload can write only `enabled: true` */ -}}
{{- $otel := deepCopy ($c.otelCollector | default dict) -}}
{{- range $k, $v := $own }}{{- $_ := set $c $k $v -}}{{- end -}}
{{- range $k, $v := ($own.otelCollector | default dict) -}}
{{- if eq $k "image" -}}
{{- $img := deepCopy ($otel.image | default dict) -}}
{{- range $ik, $iv := $v }}{{- $_ := set $img $ik $iv -}}{{- end -}}
{{- $_ := set $otel "image" $img -}}
{{- else -}}
{{- $_ := set $otel $k $v -}}
{{- end -}}
{{- end -}}
{{- $_ := set $c "otelCollector" $otel -}}
{{- $name := $own.name | default .spec.fullnameOverride | default .spec.nameOverride | default .name -}}
{{- $where := printf "opensearch settings of workload %q" .name -}}
{{- $team := required (printf "%s: team is required (helm-common.opensearch.team)" $where) $c.team -}}
{{- $logName := join "-" (compact (list $team $c.environment $name)) -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]*[a-z0-9])?$" $logName) -}}
{{- fail (printf "%s: the log name %q may only contain lowercase letters, digits and dashes (set opensearch.name)" $where $logName) -}}
{{- end -}}
{{- $_ := required (printf "%s: hosts is required (helm-common.opensearch.hosts)" $where) $c.hosts -}}
{{- $_ := required (printf "%s: image.repository is required (helm-common.opensearch.image)" $where) ($c.image | default dict).repository -}}
{{- if not $c.existingSecret -}}
{{- $_ := required (printf "%s: set existingSecret, or username and password" $where) $c.username -}}
{{- $_ := required (printf "%s: set existingSecret, or username and password" $where) $c.password -}}
{{- end -}}
{{- $workload := include "helm-common.instanceFullname" (dict "root" $root "name" .name "spec" .spec) -}}
{{- if $otel.enabled -}}
{{- $_ := required (printf "%s: otelCollector.image.repository is required (helm-common.opensearch.otelCollector.image)" $where) ($otel.image | default dict).repository -}}
{{- $_ := set $c "traces" true -}}
{{- $_ := set $c "collectorName" (printf "%s-otel-collector" ($workload | trunc 48 | trimSuffix "-")) -}}
{{- end -}}
{{- $_ := set $c "logName" $logName -}}
{{- $_ := set $c "resourceName" (printf "%s-data-prepper" ($workload | trunc 50 | trimSuffix "-")) -}}
{{- toYaml $c -}}
{{- end -}}

{{/* how a sink reaches OpenSearch. Same context as the pipelines. */}}
{{- define "helm-common.dataPrepper.connection" -}}
hosts: {{ .c.hosts | toJson }}
username: {{ .username | toJson }}
password: {{ .password | toJson }}
{{- if .c.insecure }}
insecure: true
{{- else if .c.caSecret }}
cert: /usr/share/data-prepper/opensearch-ca/ca.pem
{{- end }}
{{- end -}}

{{/* pipelines.yaml of one Data Prepper. (dict "c" <config> "username" <string> "password" <string>) */}}
{{- define "helm-common.dataPrepper.pipelines" -}}
{{- $c := .c -}}
log-pipeline:
  source:
    http:
      port: 2021
      path: /log/ingest
  {{- if $c.dataStream }}
  processor:
    # A data stream rejects events without @timestamp: use the time the event was received.
    - date:
        date_when: '/@timestamp == null'
        from_time_received: true
        destination: "@timestamp"
  {{- end }}
  sink:
    - opensearch:
        {{- include "helm-common.dataPrepper.connection" . | nindent 8 }}
        {{- if $c.dataStream }}
        index: "{{ $c.logName }}{{ if $c.podNameInIndex }}-__POD_NAME__{{ end }}-logs-stream"
        action: create
        index_type: management_disabled
        {{- else }}
        index: "{{ $c.logName }}{{ if $c.podNameInIndex }}-__POD_NAME__{{ end }}{{ $c.indexSuffix }}"
        {{- end }}
{{- if $c.traces }}
entry-pipeline:
  delay: "100"
  source:
    otel_trace_source:
      ssl: false
      port: 21890
  sink:
    - pipeline:
        name: raw-trace-pipeline
    - pipeline:
        name: service-map-pipeline
raw-trace-pipeline:
  source:
    pipeline:
      name: entry-pipeline
  processor:
    - otel_traces:
  sink:
    - opensearch:
        {{- include "helm-common.dataPrepper.connection" . | nindent 8 }}
        index_type: trace-analytics-raw
service-map-pipeline:
  delay: "100"
  source:
    pipeline:
      name: entry-pipeline
  processor:
    - service_map:
  sink:
    - opensearch:
        {{- include "helm-common.dataPrepper.connection" . | nindent 8 }}
        index_type: trace-analytics-service-map
{{- end }}
{{- end -}}

{{/* config.yaml of one OpenTelemetry Collector: OTLP/HTTP in, OTLP/gRPC out to its Data Prepper */}}
{{- define "helm-common.dataPrepper.collectorConfig" -}}
extensions:
  health_check:
    endpoint: 0.0.0.0:13133
receivers:
  otlp:
    protocols:
      http:
        endpoint: 0.0.0.0:4318
processors:
  memory_limiter:
    check_interval: 1s
    limit_percentage: 80
    spike_limit_percentage: 25
  batch: {}
exporters:
  otlp:
    endpoint: {{ .resourceName }}:21890
    compression: none
    tls:
      insecure: true
service:
  extensions: [health_check]
  pipelines:
    traces:
      receivers: [otlp]
      processors: [memory_limiter, batch]
      exporters: [otlp]
{{- end -}}

{{/* the collector of one workload. (dict "root" $ "c" <config>) */}}
{{- define "helm-common.dataPrepper.collector" -}}
{{- $root := .root -}}
{{- $c := .c -}}
{{- $o := $c.otelCollector -}}
{{- $n := $c.collectorName -}}
{{- $config := include "helm-common.dataPrepper.collectorConfig" $c -}}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $n }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    app.kubernetes.io/name: {{ $n }}
    app.kubernetes.io/instance: {{ $root.Release.Name }}
    app.kubernetes.io/managed-by: {{ $root.Release.Service }}
data:
  config.yaml: |
    {{- $config | nindent 4 }}
{{- $deployment := dict
      "enabled" true
      "fullnameOverride" $n
      "nameOverride" $n
      "replicaCount" $o.replicaCount
      "image" $o.image
      "imagePullSecrets" $c.imagePullSecrets
      "resources" $o.resources
      "args" (list "--config=/etc/otel-collector/config.yaml")
      "containerPorts" (list (dict "name" "otlp-http" "containerPort" 4318 "protocol" "TCP") (dict "name" "health" "containerPort" 13133 "protocol" "TCP"))
      "readinessProbe" (dict "httpGet" (dict "path" "/" "port" "health"))
      "livenessProbe" (dict "httpGet" (dict "path" "/" "port" "health"))
      "podAnnotations" (dict "checksum/config" (sha256sum $config))
      "extraVolumes" (list (dict "name" "config" "configMap" (dict "name" $n)))
      "extraVolumeMounts" (list (dict "name" "config" "mountPath" "/etc/otel-collector")) }}
{{ include "helm-common.component" (dict "root" $root "type" "deployment" "name" $n "spec" $deployment) }}
{{ include "helm-common.component" (dict "root" $root "type" "service" "name" $n "spec" (dict "enabled" true "fullnameOverride" $n "nameOverride" $n "ports" (list (dict "name" "otlp-http" "port" 4318 "targetPort" "otlp-http")))) }}
{{- end -}}

{{/* everything one Data Prepper needs. (dict "root" $ "c" <config>) */}}
{{- define "helm-common.dataPrepper.resources" -}}
{{- $root := .root -}}
{{- $c := .c -}}
{{- $n := $c.resourceName -}}
{{- $image := printf "%s:%s" $c.image.repository $c.image.tag -}}
{{- $fromSecret := $c.existingSecret -}}
{{- /* with an existing Secret the pipeline holds markers that an init container replaces in the pod */ -}}
{{- $username := $c.username -}}
{{- $password := $c.password -}}
{{- if $fromSecret }}{{- $username = "__OPENSEARCH_USERNAME__" -}}{{- $password = "__OPENSEARCH_PASSWORD__" -}}{{- end -}}
{{- $pipelines := include "helm-common.dataPrepper.pipelines" (dict "c" $c "username" $username "password" $password) -}}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $n }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    app.kubernetes.io/name: {{ $n }}
    app.kubernetes.io/instance: {{ $root.Release.Name }}
    app.kubernetes.io/managed-by: {{ $root.Release.Service }}
data:
  data-prepper-config.yaml: |
    ssl: false
  {{- if $fromSecret }}
  pipelines.yaml: |
    {{- $pipelines | nindent 4 }}
  {{- end }}
{{- if not $fromSecret }}
---
apiVersion: v1
kind: Secret
metadata:
  name: {{ $n }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    app.kubernetes.io/name: {{ $n }}
    app.kubernetes.io/instance: {{ $root.Release.Name }}
    app.kubernetes.io/managed-by: {{ $root.Release.Service }}
type: Opaque
stringData:
  pipelines.yaml: |
    {{- $pipelines | nindent 4 }}
{{- end }}
{{- $volumes := list
      (dict "name" "config" "configMap" (dict "name" $n))
      (dict "name" "logs" "emptyDir" (dict)) -}}
{{- $mounts := list
      (dict "name" "config" "mountPath" "/usr/share/data-prepper/config/data-prepper-config.yaml" "subPath" "data-prepper-config.yaml")
      (dict "name" "logs" "mountPath" "/usr/share/data-prepper/log") -}}
{{- $init := list -}}
{{- /* an init container fills in what is only known in the pod: the login from a Secret, the pod's name */ -}}
{{- if or $fromSecret $c.podNameInIndex -}}
{{- $volumes = append $volumes (dict "name" "pipelines" "emptyDir" (dict)) -}}
{{- $templateVolume := "config" -}}
{{- if not $fromSecret -}}
{{- $templateVolume = "pipelines-template" -}}
{{- $volumes = append $volumes (dict "name" $templateVolume "secret" (dict "secretName" $n)) -}}
{{- end -}}
{{- $lines := list "set -eu" -}}
{{- if $fromSecret -}}
{{- $volumes = append $volumes (dict "name" "credentials" "secret" (dict "secretName" $fromSecret)) -}}
{{- $lines = append $lines `u=$(cat /credentials/username)
p=$(cat /credentials/password)
u=${u//\\/\\\\}; u=${u//\"/\\\"}
p=${p//\\/\\\\}; p=${p//\"/\\\"}` -}}
{{- end -}}
{{- $lines = append $lines "t=$(cat /template/pipelines.yaml)" -}}
{{- if $fromSecret -}}
{{- $lines = append $lines `t=${t//__OPENSEARCH_USERNAME__/"$u"}
t=${t//__OPENSEARCH_PASSWORD__/"$p"}` -}}
{{- end -}}
{{- if $c.podNameInIndex -}}
{{- $lines = append $lines `t=${t//__POD_NAME__/"$HOSTNAME"}` -}}
{{- end -}}
{{- $lines = append $lines `printf '%s\n' "$t" > /pipelines/pipelines.yaml` -}}
{{- $initMounts := list (dict "name" $templateVolume "mountPath" "/template") -}}
{{- if $fromSecret -}}
{{- $initMounts = append $initMounts (dict "name" "credentials" "mountPath" "/credentials" "readOnly" true) -}}
{{- end -}}
{{- $initMounts = append $initMounts (dict "name" "pipelines" "mountPath" "/pipelines") -}}
{{- $init = list (dict "name" "opensearch-login" "image" $image "command" (list "bash" "-c" (join "\n" $lines)) "volumeMounts" $initMounts) -}}
{{- else -}}
{{- $volumes = append $volumes (dict "name" "pipelines" "secret" (dict "secretName" $n)) -}}
{{- end -}}
{{- $mounts = append $mounts (dict "name" "pipelines" "mountPath" "/usr/share/data-prepper/pipelines") -}}
{{- if and $c.caSecret (not $c.insecure) -}}
{{- $volumes = append $volumes (dict "name" "opensearch-ca" "secret" (dict "secretName" $c.caSecret)) -}}
{{- $mounts = append $mounts (dict "name" "opensearch-ca" "mountPath" "/usr/share/data-prepper/opensearch-ca" "readOnly" true) -}}
{{- end -}}
{{- $containerPorts := list (dict "name" "http-logs" "containerPort" 2021 "protocol" "TCP") (dict "name" "server" "containerPort" 4900 "protocol" "TCP") -}}
{{- $servicePorts := list (dict "name" "http-logs" "port" 2021 "targetPort" "http-logs") -}}
{{- if $c.traces -}}
{{- $containerPorts = append $containerPorts (dict "name" "otlp-traces" "containerPort" 21890 "protocol" "TCP") -}}
{{- $servicePorts = append $servicePorts (dict "name" "otlp-traces" "port" 21890 "targetPort" "otlp-traces") -}}
{{- end -}}
{{- $deployment := dict
      "enabled" true
      "fullnameOverride" $n
      "nameOverride" $n
      "replicaCount" $c.replicaCount
      "image" $c.image
      "imagePullSecrets" $c.imagePullSecrets
      "resources" $c.resources
      "containerPorts" $containerPorts
      "readinessProbe" (dict "httpGet" (dict "path" "/list" "port" "server") "initialDelaySeconds" 15 "periodSeconds" 10)
      "livenessProbe" (dict "httpGet" (dict "path" "/list" "port" "server") "initialDelaySeconds" 30 "periodSeconds" 20)
      "podAnnotations" (dict "checksum/pipelines" (sha256sum $pipelines))
      "initContainers" $init
      "extraVolumes" $volumes
      "extraVolumeMounts" $mounts }}
{{ include "helm-common.component" (dict "root" $root "type" "deployment" "name" $n "spec" $deployment) }}
{{ include "helm-common.component" (dict "root" $root "type" "service" "name" $n "spec" (dict "enabled" true "fullnameOverride" $n "nameOverride" $n "ports" $servicePorts)) }}
{{- if ($c.otelCollector | default dict).enabled }}
{{ include "helm-common.dataPrepper.collector" (dict "root" $root "c" $c) }}
{{- end }}
{{- end -}}

{{/* two workloads must not share a log name or a Data Prepper name */}}
{{- define "helm-common.dataPrepper.validate" -}}
{{- $root := . -}}
{{- $logs := dict -}}
{{- $names := dict -}}
{{- range $category, $types := .Values.components }}
{{- range $type, $instances := $types }}
{{- if has $type (list "deployment" "statefulset" "job" "cronjob") }}
{{- range $name, $spec := $instances }}
{{- if and $spec.enabled ($spec.opensearch | default dict).enabled }}
{{- $c := include "helm-common.dataPrepper.config" (dict "root" $root "name" $name "spec" $spec) | fromYaml -}}
{{- $id := printf "%s %s" $type $name -}}
{{- if hasKey $logs $c.logName }}{{- fail (printf "%s and %s would both write to %q: set opensearch.name on one of them" (index $logs $c.logName) $id $c.logName) -}}{{- end -}}
{{- if hasKey $names $c.resourceName }}{{- fail (printf "%s and %s would both create %q: give one of them another name" (index $names $c.resourceName) $id $c.resourceName) -}}{{- end -}}
{{- $_ := set $logs $c.logName $id -}}
{{- $_ := set $names $c.resourceName $id -}}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}
