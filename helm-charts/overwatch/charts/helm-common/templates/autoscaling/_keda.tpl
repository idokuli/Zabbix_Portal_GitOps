{{/*
helm-common.keda - renders a KEDA ScaledObject (keda.sh/v1alpha1) that
targets the Deployment or StatefulSet this library renders. Mutually
exclusive with helm-common.hpa in practice - once a ScaledObject exists,
KEDA creates and manages its own HPA for the target, so don't enable both.

keda.targetName, when set, overrides which workload it scales - same
resolution as helm-common.hpa's autoscaling.targetName, see _hpa.tpl's
doc comment. Falls back to this ScaledObject's own fullname when unset.
Usage: {{ include "helm-common.keda" . }}
*/}}
{{- define "helm-common.keda" -}}
{{- $keda := .Values.keda | default dict -}}
{{- $statefulset := .Values.statefulset | default dict -}}
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: {{ include "helm-common.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "helm-common.labels" . | nindent 4 }}
  {{- $annotations := include "helm-common.annotations" (dict "root" $ "extra" $keda.annotations) }}
  {{- if $annotations }}
  annotations:
    {{- $annotations | nindent 4 }}
  {{- end }}
spec:
  scaleTargetRef:
    name: {{ default (include "helm-common.fullname" .) $keda.targetName }}
    kind: {{ default (ternary "StatefulSet" "Deployment" (default false $statefulset.enabled)) $keda.targetKind }}
  {{- if $keda.pollingInterval }}
  pollingInterval: {{ $keda.pollingInterval }}
  {{- end }}
  {{- if $keda.cooldownPeriod }}
  cooldownPeriod: {{ $keda.cooldownPeriod }}
  {{- end }}
  {{- if hasKey $keda "minReplicaCount" }}
  minReplicaCount: {{ $keda.minReplicaCount }}
  {{- end }}
  {{- if $keda.maxReplicaCount }}
  maxReplicaCount: {{ $keda.maxReplicaCount }}
  {{- end }}
  {{- if $keda.idleReplicaCount }}
  idleReplicaCount: {{ $keda.idleReplicaCount }}
  {{- end }}
  {{- with $keda.fallback }}
  fallback:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $keda.advanced }}
  advanced:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $keda.triggers }}
  triggers:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end -}}
