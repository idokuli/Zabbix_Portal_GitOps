{{/*
helm-common.initContainer - renders a single init container (as a
one-item list entry). Used by helm-common.pod, ranging over
.Values.initContainers.

item shape:
  name, image, imagePullPolicy, command, args, env, envFrom, resources,
  securityContext, volumeMounts (raw, takes precedence),
  mountCommonVolumes (bool - if true and no raw volumeMounts given, reuses
  the same auto-built volumeMounts as the main container).

Usage: include "helm-common.initContainer" (dict "root" $ "item" $ic)
*/}}
{{- define "helm-common.initContainer" -}}
- name: {{ .item.name }}
  image: {{ .item.image }}
  imagePullPolicy: {{ default "IfNotPresent" .item.imagePullPolicy }}
  {{- if .item.command }}
  command:
    {{- toYaml .item.command | nindent 4 }}
  {{- end }}
  {{- if .item.args }}
  args:
    {{- toYaml .item.args | nindent 4 }}
  {{- end }}
  {{- if .item.env }}
  env:
    {{- toYaml .item.env | nindent 4 }}
  {{- end }}
  {{- if .item.envFrom }}
  envFrom:
    {{- toYaml .item.envFrom | nindent 4 }}
  {{- end }}
  {{- if .item.volumeMounts }}
  volumeMounts:
    {{- toYaml .item.volumeMounts | nindent 4 }}
  {{- else if .item.mountCommonVolumes }}
  {{- $mounts := include "helm-common.volumeMounts" .root }}
  {{- if $mounts }}
  volumeMounts:
    {{- $mounts | nindent 4 }}
  {{- end }}
  {{- end }}
  {{- with .item.resources }}
  resources:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .item.securityContext }}
  securityContext:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end -}}
