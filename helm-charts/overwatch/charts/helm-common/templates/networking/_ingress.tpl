{{/*
helm-common.ingress - renders an Ingress (networking.k8s.io/v1) pointing at
the Service this library renders (see _service.tpl). Each path's `port` may
be a string (matches a name in service.ports[]) or a number.

ingress.targetService, when set, overrides which Service the backend
points at - same resolution as helm-common.route's targetService, see
_route.tpl's doc comment. Falls back to this Ingress's own fullname when
unset.
Usage: {{ include "helm-common.ingress" . }}
*/}}
{{- define "helm-common.ingress" -}}
{{- $ingress := .Values.ingress | default dict -}}
{{- $fullname := include "helm-common.fullname" . -}}
{{- $backendServiceName := default $fullname $ingress.targetService -}}
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: {{ $fullname }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
    {{- with $ingress.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $ingress.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  {{- if $ingress.className }}
  ingressClassName: {{ $ingress.className }}
  {{- end }}
  {{- with $ingress.tls }}
  tls:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  rules:
    {{- range $ingress.hosts }}
    - host: {{ .host }}
      http:
        paths:
          {{- range .paths }}
          - path: {{ .path }}
            pathType: {{ default "Prefix" .pathType }}
            backend:
              service:
                name: {{ $backendServiceName }}
                port:
                  {{- if kindIs "string" .port }}
                  name: {{ .port }}
                  {{- else }}
                  number: {{ .port }}
                  {{- end }}
          {{- end }}
    {{- end }}
{{- end -}}
