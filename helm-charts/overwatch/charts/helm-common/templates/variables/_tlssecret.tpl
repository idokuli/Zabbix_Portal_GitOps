{{/*
helm-common.tlssecret - renders one kubernetes.io/tls Secret per entry in
.Values.tlsSecrets that has create: true. Entries with create: false are
assumed to already exist on the cluster (e.g. provisioned by cert-manager or
out-of-band on OpenShift) and are skipped here - the Deployment/StatefulSet/
etc. will still mount them by name, via the same mountSecret mechanism used
for .Values.secrets (see _volumes.tpl).
Usage: {{ include "helm-common.tlssecret" . }}
*/}}
{{- define "helm-common.tlssecret" -}}
{{- $root := . -}}
{{- range .Values.tlsSecrets }}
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
type: kubernetes.io/tls
stringData:
  tls.crt: |-
    {{- .cert | nindent 4 }}
  tls.key: |-
    {{- .key | nindent 4 }}
  {{- if .caCertificate }}
  ca.crt: |-
    {{- .caCertificate | nindent 4 }}
  {{- end }}
{{- end }}
{{- end }}
{{- end -}}
