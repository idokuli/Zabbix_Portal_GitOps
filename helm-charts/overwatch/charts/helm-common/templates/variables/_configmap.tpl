{{/*
helm-common.configmap - renders one ConfigMap per entry in .Values.configMaps
that has create: true. Entries with create: false are assumed to already
exist on the cluster and are skipped here - the Deployment/StatefulSet/etc.
will still mount them by name (see _volumes.tpl).
Usage: {{ include "helm-common.configmap" . }}
*/}}
{{- define "helm-common.configmap" -}}
{{- $root := . -}}
{{- range .Values.configMaps }}
{{- if .create }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "helm-common.configMapName" (dict "root" $root "item" .) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "helm-common.labels" $root | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $root "extra" .annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
{{- if .data }}
data:
  {{- toYaml .data | nindent 2 }}
{{- end }}
{{- if .binaryData }}
binaryData:
  {{- toYaml .binaryData | nindent 2 }}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}
