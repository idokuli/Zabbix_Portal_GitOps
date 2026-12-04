{{/*
helm-common.sharedResource - renders ONE ConfigMap/Secret/PVC that
multiple component instances mount, without any single instance "owning"
it (contrast with the create-vs-existing pattern documented on
ConfigMap/Secret/PVC, where the owner IS one specific app's own list
entry). Declared once, referenced by name:

  helm-common:
    sharedResources:
      persistence:
        shared-data:
          size: 10Gi
          accessModes: [ReadWriteMany]
          mountPath: /data
          usedBy: [backend, frontend]
      configMaps:
        app-config:
          data: {LOG_LEVEL: info}
          mountPath: /etc/config
          usedBy: [backend, frontend]
      secrets:
        db-creds:
          create: false
          existingSecretName: db-creds-external
          envFrom: true
          usedBy: [backend]

Called automatically by helm-common's own templates/render.yaml - you
don't call this yourself:

  {{- range $type, $instances := .Values.sharedResources }}
  {{- range $name, $spec := $instances }}
  {{ include "helm-common.sharedResource" (dict "root" $ "type" $type "name" $name "spec" $spec) }}
  {{- end }}
  {{- end }}

`type` is one of configMaps / secrets / persistence. `spec` is the same
shape as a normal configMaps/secrets/persistence list entry (data, size,
accessModes, cert/key, ...), plus `mountPath` (and `subPath`/`readOnly`/
`envFrom` where relevant) applied uniformly to every instance that
mounts it, and `usedBy` - the list of component instance names (the
same keys used under components.workloads.<type>.<name>) allowed to
mount it. helm-common.component reads `usedBy` for its own instance
name and injects the matching reference automatically - see
_component.tpl.

Renders the actual resource here only when `create` isn't explicitly
false (default true - this is the one place a shared resource is
actually created). `create: false` makes it a pure reference to
something that already exists outside the chart - nothing to render,
only instances to wire up via `usedBy`, which still happens, pointing
at whatever `existingConfigMapName`/`existingSecretName`/`existingClaim`
is set to (see _component.tpl's injection logic).

When `create: true` (or when create:false leaves the existingXName
field unset), the rendered/referenced name is `<Release.Name>-<key>` -
not tied to any one instance's fullname, since no single instance owns
it. Set `fullnameOverride` on the entry to use an exact name instead
(used as-is, no release prefix).

configMaps/secrets/persistence here MUST each be a map keyed by name
(same shape as components), not a YAML list. As a list, Go's range
gives back the list INDEX as the key instead of the name you wrote -
doesn't error at render time, but produces a garbage resource name
(literally containing Go's "%!s(int=N)" formatting-error text) that
Kubernetes then rejects at apply time.
*/}}
{{- define "helm-common.sharedResource" -}}
{{- $root := .root -}}
{{- $type := .type -}}
{{- $name := .name -}}
{{- $spec := .spec | default dict -}}
{{- if ne $spec.create false }}
{{- $item := merge (dict "name" $name "create" true) $spec -}}
{{- $_ := unset $item "mountPath" -}}
{{- $_ := unset $item "subPath" -}}
{{- $_ := unset $item "readOnly" -}}
{{- $_ := unset $item "envFrom" -}}
{{- $_ := unset $item "usedBy" -}}
{{- $values := dict $type (list $item) "fullnameOverride" $root.Release.Name -}}
{{- $ctx := dict "Values" $values "Release" $root.Release "Chart" $root.Chart "Capabilities" $root.Capabilities -}}
{{- $tplName := "" -}}
{{- if eq $type "configMaps" }}{{- $tplName = "helm-common.configmap" -}}{{- end -}}
{{- if eq $type "secrets" }}{{- $tplName = "helm-common.secret" -}}{{- end -}}
{{- if eq $type "persistence" }}{{- $tplName = "helm-common.pvc" -}}{{- end -}}
---
{{ include $tplName $ctx }}
{{- end -}}
{{- end -}}
