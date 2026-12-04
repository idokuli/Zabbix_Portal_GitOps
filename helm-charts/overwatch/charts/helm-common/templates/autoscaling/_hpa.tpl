{{/*
helm-common.hpa - renders a HorizontalPodAutoscaler (autoscaling/v2) that
targets the Deployment or StatefulSet this library renders.

autoscaling.targetName, when set, overrides which workload it scales -
under the components: dispatcher this is a Deployment/StatefulSet
INSTANCE NAME, resolved by _component.tpl to that instance's actual
rendered name (respecting its own fullnameOverride/nameOverride) before
this template ever sees it. Falls back to this HPA's own fullname when
unset - the previous, same-name-assumed behavior, unchanged for anyone
not using it.
Usage: {{ include "helm-common.hpa" . }}
*/}}
{{- define "helm-common.hpa" -}}
{{- $autoscaling := .Values.autoscaling | default dict -}}
{{- $statefulset := .Values.statefulset | default dict -}}
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $autoscaling.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: {{ default (ternary "StatefulSet" "Deployment" (default false $statefulset.enabled)) $autoscaling.targetKind }}
    name: {{ default (include "helm-common.fullname" .) $autoscaling.targetName }}
  minReplicas: {{ $autoscaling.minReplicas }}
  maxReplicas: {{ $autoscaling.maxReplicas }}
  metrics:
    {{- if $autoscaling.metrics }}
    {{- toYaml $autoscaling.metrics | nindent 4 }}
    {{- else }}
    {{- if $autoscaling.targetCPUUtilizationPercentage }}
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: {{ $autoscaling.targetCPUUtilizationPercentage }}
    {{- end }}
    {{- if $autoscaling.targetMemoryUtilizationPercentage }}
    - type: Resource
      resource:
        name: memory
        target:
          type: Utilization
          averageUtilization: {{ $autoscaling.targetMemoryUtilizationPercentage }}
    {{- end }}
    {{- end }}
  {{- with $autoscaling.behavior }}
  behavior:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end -}}
