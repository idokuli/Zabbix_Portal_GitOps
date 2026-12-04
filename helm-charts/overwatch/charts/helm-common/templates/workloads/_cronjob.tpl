{{/*
helm-common.cronjob - renders a CronJob.
Note: set `restartPolicy: Never` (or `OnFailure`) at the root of your
values.yaml when using this, since CronJob pods cannot use restartPolicy: Always.
Usage: {{ include "helm-common.cronjob" . }}
*/}}
{{- define "helm-common.cronjob" -}}
{{- $cronjob := .Values.cronjob | default dict -}}
apiVersion: batch/v1
kind: CronJob
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $cronjob.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  schedule: {{ $cronjob.schedule | quote }}
  {{- if $cronjob.concurrencyPolicy }}
  concurrencyPolicy: {{ $cronjob.concurrencyPolicy }}
  {{- end }}
  {{- if $cronjob.suspend }}
  suspend: {{ $cronjob.suspend }}
  {{- end }}
  {{- if $cronjob.startingDeadlineSeconds }}
  startingDeadlineSeconds: {{ $cronjob.startingDeadlineSeconds }}
  {{- end }}
  {{- if $cronjob.successfulJobsHistoryLimit }}
  successfulJobsHistoryLimit: {{ $cronjob.successfulJobsHistoryLimit }}
  {{- end }}
  {{- if $cronjob.failedJobsHistoryLimit }}
  failedJobsHistoryLimit: {{ $cronjob.failedJobsHistoryLimit }}
  {{- end }}
  jobTemplate:
    spec:
      {{- if $cronjob.completions }}
      completions: {{ $cronjob.completions }}
      {{- end }}
      {{- if $cronjob.parallelism }}
      parallelism: {{ $cronjob.parallelism }}
      {{- end }}
      {{- if $cronjob.backoffLimit }}
      backoffLimit: {{ $cronjob.backoffLimit }}
      {{- end }}
      {{- if $cronjob.activeDeadlineSeconds }}
      activeDeadlineSeconds: {{ $cronjob.activeDeadlineSeconds }}
      {{- end }}
      {{- if $cronjob.ttlSecondsAfterFinished }}
      ttlSecondsAfterFinished: {{ $cronjob.ttlSecondsAfterFinished }}
      {{- end }}
      template:
        {{- include "helm-common.pod" . | nindent 8 }}
{{- end -}}
