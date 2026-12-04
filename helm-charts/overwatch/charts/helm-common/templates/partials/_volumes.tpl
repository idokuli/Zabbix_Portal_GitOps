{{/*
mountConfigMap / mountSecrets / mountVol primitives.

Each of these comes as a `.volume` half (rendered into the Pod's spec.volumes)
and a `.mount` half (rendered into a container's volumeMounts). They are
called both directly (for custom use) and by the aggregators below, which
wire them up automatically from .Values.configMaps / .Values.secrets /
.Values.tlsSecrets / .Values.persistence for the main container.
mountSecret is also reused for .Values.tlsSecrets, since both are plain
Kubernetes Secrets mounted the same way - only the resource template that
creates them differs (see _secret.tpl vs _tlssecret.tpl).

All take: (dict "root" $ "item" <list-item>)
*/}}

{{- define "helm-common.mountConfigMap.volume" -}}
- name: {{ .item.name }}
  configMap:
    name: {{ include "helm-common.configMapName" . }}
    {{- if .item.defaultMode }}
    defaultMode: {{ .item.defaultMode }}
    {{- end }}
    {{- if .item.items }}
    items:
      {{- toYaml .item.items | nindent 6 }}
    {{- end }}
    {{- if .item.optional }}
    optional: {{ .item.optional }}
    {{- end }}
{{- end -}}

{{- define "helm-common.mountConfigMap.mount" -}}
- name: {{ .item.name }}
  mountPath: {{ .item.mountPath }}
  {{- if .item.subPath }}
  subPath: {{ .item.subPath }}
  {{- end }}
  readOnly: {{ default true .item.readOnly }}
{{- end -}}

{{- define "helm-common.mountSecret.volume" -}}
- name: {{ .item.name }}
  secret:
    secretName: {{ include "helm-common.secretName" . }}
    {{- if .item.defaultMode }}
    defaultMode: {{ .item.defaultMode }}
    {{- end }}
    {{- if .item.items }}
    items:
      {{- toYaml .item.items | nindent 6 }}
    {{- end }}
    {{- if .item.optional }}
    optional: {{ .item.optional }}
    {{- end }}
{{- end -}}

{{- define "helm-common.mountSecret.mount" -}}
- name: {{ .item.name }}
  mountPath: {{ .item.mountPath }}
  {{- if .item.subPath }}
  subPath: {{ .item.subPath }}
  {{- end }}
  readOnly: {{ default true .item.readOnly }}
{{- end -}}

{{/*
Generic volume backed by a PersistentVolumeClaim (from .Values.persistence).
*/}}
{{- define "helm-common.mountVol.volume" -}}
- name: {{ .item.name }}
  persistentVolumeClaim:
    claimName: {{ include "helm-common.pvcClaimName" . }}
{{- end -}}

{{- define "helm-common.mountVol.mount" -}}
- name: {{ .item.name }}
  mountPath: {{ .item.mountPath }}
  {{- if .item.subPath }}
  subPath: {{ .item.subPath }}
  {{- end }}
  {{- /* written only when true: the cluster drops readOnly: false, which keeps ArgoCD OutOfSync */ -}}
  {{- if .item.readOnly }}
  readOnly: true
  {{- end }}
{{- end -}}

{{/*
Aggregator: builds the full spec.volumes list for the Pod from
.Values.configMaps / .Values.secrets / .Values.persistence (only entries
with a mountPath set) plus any raw .Values.extraVolumes.
Usage: include "helm-common.volumes" $
*/}}
{{- define "helm-common.volumes" -}}
{{- $root := . -}}
{{- $volumes := list -}}
{{- range .Values.configMaps }}
{{- if .mountPath }}
{{- $volumes = append $volumes (include "helm-common.mountConfigMap.volume" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- range .Values.secrets }}
{{- if .mountPath }}
{{- $volumes = append $volumes (include "helm-common.mountSecret.volume" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- range .Values.tlsSecrets }}
{{- if .mountPath }}
{{- $volumes = append $volumes (include "helm-common.mountSecret.volume" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- range .Values.persistence }}
{{- if .mountPath }}
{{- $volumes = append $volumes (include "helm-common.mountVol.volume" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- with .Values.extraVolumes }}
{{- $volumes = append $volumes (toYaml .) }}
{{- end }}
{{- join "\n" $volumes -}}
{{- end -}}

{{/*
Aggregator: builds the main container's volumeMounts from the same sources,
plus any raw .Values.extraVolumeMounts.
Usage: include "helm-common.volumeMounts" $
*/}}
{{- define "helm-common.volumeMounts" -}}
{{- $root := . -}}
{{- $mounts := list -}}
{{- range .Values.configMaps }}
{{- if .mountPath }}
{{- $mounts = append $mounts (include "helm-common.mountConfigMap.mount" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- range .Values.secrets }}
{{- if .mountPath }}
{{- $mounts = append $mounts (include "helm-common.mountSecret.mount" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- range .Values.tlsSecrets }}
{{- if .mountPath }}
{{- $mounts = append $mounts (include "helm-common.mountSecret.mount" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- range .Values.persistence }}
{{- if .mountPath }}
{{- $mounts = append $mounts (include "helm-common.mountVol.mount" (dict "root" $root "item" .)) }}
{{- end }}
{{- end }}
{{- with .Values.extraVolumeMounts }}
{{- $mounts = append $mounts (toYaml .) }}
{{- end }}
{{- join "\n" $mounts -}}
{{- end -}}

{{/*
Aggregator: builds the main container's envFrom from configMaps/secrets
flagged envFrom: true, plus any raw .Values.envFrom.
Usage: include "helm-common.envFrom" $
*/}}
{{- define "helm-common.envFrom" -}}
{{- $root := . -}}
{{- $entries := list -}}
{{- range .Values.configMaps }}
{{- if .envFrom }}
{{- $entries = append $entries (printf "- configMapRef:\n    name: %s" (include "helm-common.configMapName" (dict "root" $root "item" .))) }}
{{- end }}
{{- end }}
{{- range .Values.secrets }}
{{- if .envFrom }}
{{- $entries = append $entries (printf "- secretRef:\n    name: %s" (include "helm-common.secretName" (dict "root" $root "item" .))) }}
{{- end }}
{{- end }}
{{- range .Values.tlsSecrets }}
{{- if .envFrom }}
{{- $entries = append $entries (printf "- secretRef:\n    name: %s" (include "helm-common.secretName" (dict "root" $root "item" .))) }}
{{- end }}
{{- end }}
{{- with .Values.envFrom }}
{{- $entries = append $entries (toYaml .) }}
{{- end }}
{{- join "\n" $entries -}}
{{- end -}}
