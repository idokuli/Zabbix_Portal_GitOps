{{/*
helm-common.probes - renders livenessProbe/readinessProbe/startupProbe from
.Values.livenessProbe / .Values.readinessProbe / .Values.startupProbe as-is
(raw Kubernetes probe objects). Not a standalone resource - meant to be
included inside a container block.
Usage: include "helm-common.probes" $
*/}}
{{- define "helm-common.probes" -}}
{{- with .Values.livenessProbe }}
livenessProbe:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.readinessProbe }}
readinessProbe:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.startupProbe }}
startupProbe:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end -}}
