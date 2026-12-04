{{/*
helm-common.secret - renders one Secret per entry in .Values.secrets that has
create: true. Entries with create: false are assumed to already exist on the
cluster (e.g. provisioned out-of-band on OpenShift) and are skipped here -
the Deployment/StatefulSet/etc. will still mount them by name.
Usage: {{ include "helm-common.secret" . }}
*/}}
{{- define "helm-common.secret" -}}
{{- $root := . -}}
{{- range .Values.secrets }}
{{- if .create }}
---
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "helm-common.secretName" (dict "root" $root "item" .) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "helm-common.labels" $root | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $root "extra" .annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
type: {{ default "Opaque" .type }}
{{- if .data }}
data:
  {{- toYaml .data | nindent 2 }}
{{- end }}
{{- if .stringData }}
stringData:
  {{- toYaml .stringData | nindent 2 }}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}
