{{/*
helm-common.job - renders a Job.
Note: set `restartPolicy: Never` (or `OnFailure`) at the root of your
values.yaml when using this, since Jobs cannot use restartPolicy: Always.
Usage: {{ include "helm-common.job" . }}
*/}}
{{- define "helm-common.job" -}}
{{- $job := .Values.job | default dict -}}
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $job.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  {{- if $job.completions }}
  completions: {{ $job.completions }}
  {{- end }}
  {{- if $job.parallelism }}
  parallelism: {{ $job.parallelism }}
  {{- end }}
  {{- if $job.backoffLimit }}
  backoffLimit: {{ $job.backoffLimit }}
  {{- end }}
  {{- if $job.activeDeadlineSeconds }}
  activeDeadlineSeconds: {{ $job.activeDeadlineSeconds }}
  {{- end }}
  {{- if $job.ttlSecondsAfterFinished }}
  ttlSecondsAfterFinished: {{ $job.ttlSecondsAfterFinished }}
  {{- end }}
  template:
    {{- include "helm-common.pod" . | nindent 4 }}
{{- end -}}
