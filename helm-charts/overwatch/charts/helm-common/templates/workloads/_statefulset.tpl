{{/*
helm-common.statefulset - renders a StatefulSet.
Usage: {{ include "helm-common.statefulset" . }}
*/}}
{{- define "helm-common.statefulset" -}}
{{- $statefulset := .Values.statefulset | default dict -}}
{{- $autoscaling := .Values.autoscaling | default dict -}}
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $statefulset.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  serviceName: {{ default (include "helm-common.fullname" .) $statefulset.serviceName }}
  {{- if not $autoscaling.enabled }}
  replicas: {{ default 1 $statefulset.replicaCount }}
  {{- end }}
  {{- with $statefulset.updateStrategy }}
  updateStrategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- if $statefulset.podManagementPolicy }}
  podManagementPolicy: {{ $statefulset.podManagementPolicy }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "helm-common.selectorLabels" . | nindent 6 }}
  template:
    {{- include "helm-common.pod" . | nindent 4 }}
  {{- with $statefulset.volumeClaimTemplates }}
  volumeClaimTemplates:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end -}}
