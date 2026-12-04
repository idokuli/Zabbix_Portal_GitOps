{{/*
helm-common.pvc - renders one PersistentVolumeClaim per entry in
.Values.persistence that has create: true. Entries with create: false are
assumed to already exist (existingClaim) and are skipped here - the
Deployment/StatefulSet/etc. will still mount them by claim name.
Usage: {{ include "helm-common.pvc" . }}
*/}}
{{- define "helm-common.pvc" -}}
{{- $root := . -}}
{{- range .Values.persistence }}
{{- if .create }}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: {{ include "helm-common.pvcClaimName" (dict "root" $root "item" .) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "helm-common.labels" $root | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $root "extra" .annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  accessModes:
    {{- toYaml (default (list "ReadWriteOnce") .accessModes) | nindent 4 }}
  {{- if .storageClass }}
  storageClassName: {{ .storageClass }}
  {{- end }}
  {{- if .volumeMode }}
  volumeMode: {{ .volumeMode }}
  {{- end }}
  resources:
    requests:
      storage: {{ .size }}
{{- end }}
{{- end }}
{{- end -}}
