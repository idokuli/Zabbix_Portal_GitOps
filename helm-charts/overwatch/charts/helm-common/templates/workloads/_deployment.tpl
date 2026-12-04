{{/*
helm-common.deployment - renders a Deployment.
Usage (from the consuming chart's templates/deployment.yaml):
  {{ include "helm-common.deployment" . }}
*/}}
{{- define "helm-common.deployment" -}}
{{- $deployment := .Values.deployment | default dict -}}
{{- $autoscaling := .Values.autoscaling | default dict -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $deployment.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  {{- if not $autoscaling.enabled }}
  replicas: {{ default 1 $deployment.replicaCount }}
  {{- end }}
  {{- with $deployment.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- if $deployment.revisionHistoryLimit }}
  revisionHistoryLimit: {{ $deployment.revisionHistoryLimit }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "helm-common.selectorLabels" . | nindent 6 }}
  template:
    {{- include "helm-common.pod" . | nindent 4 }}
{{- end -}}
