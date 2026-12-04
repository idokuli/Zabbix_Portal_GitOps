{{/*
helm-common.container - renders the main application container (as a single
-item list entry, ready to drop under spec.containers). Reads straight off
the consuming chart's root .Values (image, command, args, env, resources,
containerPorts, securityContext, probes) and auto-wires volumeMounts/envFrom
via the mountConfigMap/mountSecrets/mountVol aggregators.
Usage: include "helm-common.container" $
*/}}
{{- define "helm-common.container" -}}
{{- $image := .Values.image | default dict -}}
- name: {{ include "helm-common.name" . }}
  image: "{{ $image.repository }}:{{ default .Chart.AppVersion $image.tag }}"
  imagePullPolicy: {{ default "IfNotPresent" $image.pullPolicy }}
  {{- if .Values.command }}
  command:
    {{- toYaml .Values.command | nindent 4 }}
  {{- end }}
  {{- if .Values.args }}
  args:
    {{- toYaml .Values.args | nindent 4 }}
  {{- end }}
  {{- $containerPorts := .Values.containerPorts -}}
  {{- if not $containerPorts }}
  {{- $svc := .Values.service | default dict -}}
  {{- if and $svc.enabled $svc.ports }}
  {{- $containerPorts = include "helm-common.derivedContainerPorts" $svc.ports | fromYamlArray -}}
  {{- end }}
  {{- end }}
  {{- if $containerPorts }}
  ports:
    {{- toYaml $containerPorts | nindent 4 }}
  {{- end }}
  {{- if .Values.env }}
  env:
    {{- toYaml .Values.env | nindent 4 }}
  {{- end }}
  {{- $envFrom := include "helm-common.envFrom" . }}
  {{- if $envFrom }}
  envFrom:
    {{- $envFrom | nindent 4 }}
  {{- end }}
  {{- $volumeMounts := include "helm-common.volumeMounts" . }}
  {{- if $volumeMounts }}
  volumeMounts:
    {{- $volumeMounts | nindent 4 }}
  {{- end }}
  {{- with .Values.resources }}
  resources:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .Values.securityContext }}
  securityContext:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- if .Values.workingDir }}
  workingDir: {{ .Values.workingDir }}
  {{- end }}
  {{- $probes := trimPrefix "\n" (include "helm-common.probes" .) }}
  {{- if $probes }}
  {{- $probes | nindent 2 }}
  {{- end }}
{{- end -}}
