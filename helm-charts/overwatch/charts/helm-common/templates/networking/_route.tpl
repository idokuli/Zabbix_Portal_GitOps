{{/*
helm-common.route - renders an OpenShift Route pointing at the Service this
library renders (see _service.tpl). route.port.targetPort should reference
one of service.ports[].name.

route.targetService, when set, overrides which Service it points at -
under the components: dispatcher this is a Service INSTANCE NAME (the
sibling's own key under components.networking.service), resolved by
_component.tpl to that instance's actual rendered name (respecting its
own fullnameOverride/nameOverride) before this template ever sees it.
Falls back to this Route's own fullname when unset - the previous,
same-name-assumed behavior, unchanged for anyone not using it.
Usage: {{ include "helm-common.route" . }}
*/}}
{{- define "helm-common.route" -}}
{{- $route := .Values.route | default dict -}}
{{- $tls := $route.tls | default dict -}}
{{- $port := $route.port | default dict -}}
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $route.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  {{- if $route.host }}
  host: {{ $route.host }}
  {{- end }}
  {{- if $route.path }}
  path: {{ $route.path }}
  {{- end }}
  to:
    kind: Service
    name: {{ default (include "helm-common.fullname" .) $route.targetService }}
    weight: 100
  port:
    targetPort: {{ $port.targetPort }}
  {{- if $route.wildcardPolicy }}
  wildcardPolicy: {{ $route.wildcardPolicy }}
  {{- end }}
  {{- if $tls.enabled }}
  tls:
    termination: {{ default "edge" $tls.termination }}
    {{- if $tls.insecureEdgeTerminationPolicy }}
    insecureEdgeTerminationPolicy: {{ $tls.insecureEdgeTerminationPolicy }}
    {{- end }}
    {{- if $tls.certificate }}
    certificate: |-
      {{- $tls.certificate | nindent 6 }}
    {{- end }}
    {{- if $tls.key }}
    key: |-
      {{- $tls.key | nindent 6 }}
    {{- end }}
    {{- if $tls.caCertificate }}
    caCertificate: |-
      {{- $tls.caCertificate | nindent 6 }}
    {{- end }}
    {{- if $tls.destinationCACertificate }}
    destinationCACertificate: |-
      {{- $tls.destinationCACertificate | nindent 6 }}
    {{- end }}
  {{- end }}
{{- end -}}
