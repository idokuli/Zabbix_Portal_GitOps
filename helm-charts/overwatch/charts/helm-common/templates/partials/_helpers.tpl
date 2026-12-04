{{/*
Common name/label/reference helpers. All helm-common templates expect to be
called with the CONSUMING chart's root context (the `.` that has .Values,
.Chart, .Release, etc. from the app chart, not from helm-common itself).
*/}}

{{/*
Expand the name of the chart.
*/}}
{{- define "helm-common.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name (used as the base name for every
resource this library renders, unless overridden per-resource).
*/}}
{{- define "helm-common.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Same computation as helm-common.fullname, but for an ARBITRARY component
instance's raw (name, spec) pair rather than the current template's own
.Values - used to resolve a components: cross-reference (e.g. a Route's
targetService) to that OTHER instance's actual rendered name, honoring
whatever fullnameOverride/nameOverride that instance itself set, instead
of assuming every connected resource shares the same name.
Usage: include "helm-common.instanceFullname" (dict "root" $root "name" $name "spec" $spec)
*/}}
{{- define "helm-common.instanceFullname" -}}
{{- $root := .root -}}
{{- $name := .name -}}
{{- $spec := .spec | default dict -}}
{{- if $spec.fullnameOverride -}}
{{- $spec.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $override := default $name $spec.nameOverride -}}
{{- if contains $override $root.Release.Name -}}
{{- $root.Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" $root.Release.Name $override | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "helm-common.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Standard labels (chart/version/managed-by + selector labels + user-supplied commonLabels).
*/}}
{{- define "helm-common.labels" -}}
helm.sh/chart: {{ include "helm-common.chart" . }}
{{ include "helm-common.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- with .Values.commonLabels }}
{{ toYaml . }}
{{- end }}
{{- end -}}

{{/*
Merged annotations: .Values.commonAnnotations plus a resource-specific
extra dict (e.g. deployment.annotations), extra taking precedence on key
collisions. Renders nothing (not even an empty "annotations:" key) if the
merged result is empty.
Usage: include "helm-common.annotations" (dict "root" $ "extra" $deployment.annotations)
*/}}
{{- define "helm-common.annotations" -}}
{{- $merged := merge (.extra | default dict) (.root.Values.commonAnnotations | default dict) -}}
{{- with $merged }}
{{- toYaml . }}
{{- end }}
{{- end -}}

{{/*
Selector labels. These are used as both Pod labels and Service/Deployment
selectors, so they must stay stable across releases - never add
commonLabels/podLabels here.
*/}}
{{- define "helm-common.selectorLabels" -}}
app.kubernetes.io/name: {{ include "helm-common.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
ServiceAccount name. helm-common never creates a ServiceAccount (OpenShift
projects normally already have one) - it just lets you point workloads at an
existing one, defaulting to "default".
*/}}
{{- define "helm-common.serviceAccountName" -}}
{{- $serviceAccount := .Values.serviceAccount | default dict -}}
{{- default "default" $serviceAccount.name -}}
{{- end -}}

{{/*
Resolve the name of a ConfigMap list item.
Usage: include "helm-common.configMapName" (dict "root" $ "item" $cm)
If item.create is true, the ConfigMap is one this chart renders, named
"<fullname>-<item.name>" (or item.fullnameOverride as-is, if set - only
sharedResources entries use this). If false, item.existingConfigMapName (or item.name)
is used as-is, referencing a ConfigMap that already exists on the cluster.
*/}}
{{- define "helm-common.configMapName" -}}
{{- if .item.create -}}
{{- if .item.fullnameOverride -}}{{- .item.fullnameOverride -}}{{- else -}}{{- printf "%s-%s" (include "helm-common.fullname" .root) .item.name -}}{{- end -}}
{{- else -}}
{{- default .item.name .item.existingConfigMapName -}}
{{- end -}}
{{- end -}}

{{/*
Resolve the name of a Secret list item. Same create-vs-existing semantics as
helm-common.configMapName.
Usage: include "helm-common.secretName" (dict "root" $ "item" $secret)
*/}}
{{- define "helm-common.secretName" -}}
{{- if .item.create -}}
{{- if .item.fullnameOverride -}}{{- .item.fullnameOverride -}}{{- else -}}{{- printf "%s-%s" (include "helm-common.fullname" .root) .item.name -}}{{- end -}}
{{- else -}}
{{- default .item.name .item.existingSecretName -}}
{{- end -}}
{{- end -}}

{{/*
Resolve the claim name of a persistence list item. Same create-vs-existing
semantics, using existingClaim instead of a create flag on the mount side.
Usage: include "helm-common.pvcClaimName" (dict "root" $ "item" $pvc)
*/}}
{{- define "helm-common.pvcClaimName" -}}
{{- if .item.create -}}
{{- if .item.fullnameOverride -}}{{- .item.fullnameOverride -}}{{- else -}}{{- printf "%s-%s" (include "helm-common.fullname" .root) .item.name -}}{{- end -}}
{{- else -}}
{{- default .item.name .item.existingClaim -}}
{{- end -}}
{{- end -}}

{{/*
Turn a Service's `ports` list into container ports, so a Deployment/StatefulSet
that declares no `containerPorts` of its own still exposes the port(s) its
Service sends traffic to. Input: the Service ports list.
- numeric targetPort -> that is the number the container listens on
- no targetPort      -> the Service `port` is used
- named targetPort   -> the name is kept, the number comes from `port`
Output: a YAML list (empty string when there are no ports).
*/}}
{{- define "helm-common.derivedContainerPorts" -}}
{{- $out := list -}}
{{- $seen := dict -}}
{{- range . }}
{{- $num := 0 -}}
{{- $pname := .name -}}
{{- if and .targetPort (not (kindIs "string" .targetPort)) }}
{{- $num = int .targetPort -}}
{{- else }}
{{- $num = int .port -}}
{{- if .targetPort }}{{- $pname = .targetPort -}}{{- end }}
{{- end }}
{{- $key := toString $num -}}
{{- if and $num (not (hasKey $seen $key)) }}
{{- $_ := set $seen $key true -}}
{{- $entry := dict "containerPort" $num "protocol" (default "TCP" .protocol) -}}
{{- if $pname }}{{- $_ := set $entry "name" $pname -}}{{- end }}
{{- $out = append $out $entry -}}
{{- end }}
{{- end }}
{{- if $out }}{{- toYaml $out -}}{{- end }}
{{- end -}}
