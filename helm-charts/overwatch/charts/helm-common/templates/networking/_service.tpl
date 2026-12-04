{{/*
helm-common.service - renders a Service.
Usage: {{ include "helm-common.service" . }}
*/}}
{{- define "helm-common.service" -}}
{{- $service := .Values.service | default dict -}}
apiVersion: v1
kind: Service
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
    {{- with $service.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $service.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  type: {{ default "ClusterIP" $service.type }}
  {{- with $service.ports }}
  ports:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    {{- include "helm-common.selectorLabels" . | nindent 4 }}
{{- end -}}
