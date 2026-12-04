# helm-common

Shared Helm chart library (`type: application`, not a library chart) of
reusable templates for Deployment, StatefulSet, Job, CronJob, ConfigMap,
Secret, TLS Secret, PVC, Service, Route (OpenShift), Ingress, HPA, and
KEDA ScaledObject, plus supporting partials (probes, container/pod,
volume mounts, init containers). Its own `templates/render.yaml` renders
automatically as part of any consuming release — a consumer chart needs
**zero template files of its own** for the default pattern below.

> **Full documentation:** this README is a quick reference. For the
> complete guide — concepts, a per-resource reference, the full values
> contract, and CI/CD integration — see the [MkDocs site](docs/index.md)
> (`pip install -r docs/requirements.txt && mkdocs serve`).

## Using it from a consuming chart (default: zero template files)

1. Add it as a dependency in the app chart's `Chart.yaml`:

   ```yaml
   dependencies:
     - name: helm-common
       version: 1.0.0
       repository: "file://../helm-common"   # or an OCI/http chart repo in CI/CD
   ```

   `helm dependency update` will fetch/package it into `charts/`.

2. Declare resources under a top-level `helm-common:` key in the app
   chart's own `values.yaml` — standard Helm subchart scoping, since
   `helm-common` is a real dependency named `helm-common`, not a library
   chart:

   ```yaml
   helm-common:
     components:
       workloads:
         deployment:
           orders-api:
             enabled: true
             image: {repository: quay.io/acme/orders-api, tag: "1.4.0"}
             containerPorts: [{name: http, containerPort: 8080}]
             env:
               - name: LOG_LEVEL
                 value: info
             replicaCount: 2
       networking:
         service:
           orders-api:
             enabled: true
             ports: [{name: http, port: 80, targetPort: 8080}]
   ```

   `components.<category>.<type>.<name>` — resource type first, instance
   name second; `<category>` is purely a readability label. Every
   instance sharing a name is understood to belong to the same app,
   which is what lets one chart deploy **one release, multiple apps**
   from a single `values.yaml` with no template changes as you add more.
   That's it — no `templates/` directory needed at all. See the docs
   site's Concepts → Multiple apps, one release for the full mechanics.

`helm-common.component` reconstructs each instance's flattened values
into the nested shape its underlying template expects; ConfigMap/Secret/
TLS Secret/PVC declared in that instance's own `configMaps`/`secrets`/
`tlsSecrets`/`persistence` lists render automatically alongside it, same
as a single-app chart.

### Sharing a ConfigMap/Secret/PVC across several apps

Declare it once under `sharedResources`, list which instances mount it
— no per-app duplication:

```yaml
helm-common:
  sharedResources:
    configMaps:
      shared-flags:
        data: {FEATURE_X: "true"}
        mountPath: /etc/shared
        usedBy: [backend, frontend]
```

See `helm-common.sharedResource` in the docs site's Reference → Partials
for the full mechanics, including `secrets`/`persistence` and the
`create: false` (external, pure-reference) form.

### The alternative: writing your own wrapper template

Calling `helm-common`'s named templates directly, from your own
`templates/*.yaml` files with your own root context, still works and
needs no `helm-common:` wrapper — values stay flat at the root instead:

```yaml
# templates/deployment.yaml
{{- if .Values.deployment.enabled }}
{{ include "helm-common.deployment" . }}
{{- end }}
```

```yaml
# templates/configmap.yaml
{{ include "helm-common.configmap" . }}
# templates/secret.yaml
{{ include "helm-common.secret" . }}
# templates/pvc.yaml
{{ include "helm-common.pvc" . }}
```

ConfigMap/Secret/PVC templates loop over their respective values lists
internally and only emit a resource per entry that has `create: true`,
so they don't need an `if` gate — they render nothing when the list is
empty. See [`examples/orders-api`](examples/orders-api) or
[`examples/sample-app`](examples/sample-app) for this pattern worked
out fully; [`examples/umbrella-example`](examples/umbrella-example) for
the default zero-template-file pattern above.

A typical app only enables **one** of Deployment/StatefulSet/Job/CronJob
per instance, since they all share the same pod-spec fields (`image`,
`command`, `env`, `resources`, probes, ...) — you're describing one pod
spec, wired into whichever workload controller you pick.

## A Data Prepper per workload (`opensearch`)

Set `opensearch.enabled: true` on a deployment, statefulset, job or cronjob under `components:` and that workload gets its
own Data Prepper (Deployment, Service, config) and the env var `DATA_PREPPER_URL`. Off by default.

```yaml
helm-common:
  opensearch:                     # shared by every flagged workload
    team: devops
    hosts: ["https://opensearch.<namespace>.svc:9200"]
    existingSecret: devops-writer # Secret with keys username and password
    # insecure: false                   # the default is true (certificate not checked)
    image: {repository: <your-registry>/data-prepper}
  components:
    workloads:
      deployment:
        orders-api:
          enabled: true
          image: {repository: <your-registry>/orders-api, tag: "1.0.0"}
          opensearch: {enabled: true}
        billing:
          enabled: true
          image: {repository: <your-registry>/billing, tag: "1.0.0"}
          opensearch: {enabled: true, dataStream: false, name: payments}
```

**The app must send its logs.** A Data Prepper does not read the pod's console output. POST a JSON array to
`$DATA_PREPPER_URL`, for example `[{"level":"INFO","message":"hello"}]`.

| Setting | Result |
|---|---|
| `dataStream: true` (default) | `<team>[-<environment>]-<name>-logs-stream` |
| `dataStream: false` | `<team>[-<environment>]-<name><indexSuffix>`, daily by default |
| `name` | `opensearch.name`, else `fullnameOverride`, else `nameOverride`, else the workload's key |

All settings and defaults are under `opensearch:` in `values.yaml`; any of them can be repeated under a workload.
Rendering stops with a message if a required one is missing, a name is invalid, or two workloads would share a name.

**Needed in OpenSearch first** (the library does not create them): a user with write access to `<team>-*`
(`indices_all` on `<team>-*`, `indices:admin/aliases/get` on `*`, cluster `cluster_composite_ops`, `cluster_monitor`,
`indices:admin/template/*`, `indices:admin/index_template/*`), and for data streams an index template for `*-logs-stream`
with `data_stream` that exists **before** the first log.

`podNameInIndex: true` adds the **Data Prepper's** pod name to the log name (not your app's):
`<team>-<name>-<data-prepper-pod>-logs-stream`, or `<team>-<name>-<data-prepper-pod>-logs-<date>`. Every new pod (redeploy,
restart by rollout, each replica) starts a new data stream or index, so their number keeps growing. Pod names longer than
63 characters are cut.

**Know before using it**

- Each flagged workload costs one Data Prepper: 1 CPU / 2Gi requested by default.
- Port 2021 has no login: any pod that can reach the Service can send to it.
- A job's Data Prepper keeps running, and may not be ready when the job starts: retry the send.
- Traces are off. `traces: true` also opens OTLP over **gRPC** on port 21890 (no TLS, no login). Send to
  `http://<release>-<workload>-data-prepper:21890`. Spans go to the `otel-v1-apm-*` indices shared by all teams, and
  the writer also needs `indices_all` on `otel-v1-apm-*` and the ISM cluster permissions.
  Without the collector below, the library does not set the app's variables. Add them to the workload's `env`:
  `OTEL_EXPORTER_OTLP_ENDPOINT` (the address above), `OTEL_EXPORTER_OTLP_PROTOCOL=grpc`, `OTEL_SERVICE_NAME=<team>-<app>`.
- `otelCollector: {enabled: true}` is for apps that send traces over OTLP/**HTTP**. It adds a collector
  (`<release>-<workload>-otel-collector`, port 4318, no TLS or login) that forwards to the Data Prepper over gRPC,
  turns `traces` on and sets the app's `OTEL_*` variables. A variable in the workload's `env` is kept; one that comes
  only through `envFrom` is overridden. Requires `otelCollector.image.repository`. Logs do not go through it.
- The `apps:` and single-app patterns do not support the flag.
- With `existingSecret`, restart the Data Prepper after the Secret changes.

## Reusing an existing ConfigMap/Secret/PVC on OpenShift

Every `configMaps` / `secrets` / `persistence` list entry has `create: true|false`:

```yaml
configMaps:
  - name: app-config          # created by this chart as "<fullname>-app-config"
    create: true
    data:
      APP_MODE: production
    mountPath: /etc/config
  - name: legacy-config        # already exists on the cluster - just reference it
    create: false
    existingConfigMapName: legacy-config
    mountPath: /etc/legacy

secrets:
  - name: db-creds
    create: false
    existingSecretName: db-creds
    mountPath: /etc/secret/db
    envFrom: true              # also inject via envFrom

tlsSecrets:                    # type: kubernetes.io/tls, same semantics
  - name: app-tls
    create: true
    cert: |
      -----BEGIN CERTIFICATE-----
      ...
      -----END CERTIFICATE-----
    key: |
      -----BEGIN PRIVATE KEY-----
      ...
      -----END PRIVATE KEY-----
    mountPath: /etc/tls
  - name: external-tls          # e.g. cert-manager-issued, already exists
    create: false
    existingSecretName: external-tls
    mountPath: /etc/tls-external

persistence:
  - name: shared
    create: false
    existingClaim: shared-pvc
    mountPath: /shared
```

`create: false` entries are skipped by `helm-common.configmap` /
`helm-common.secret` / `helm-common.tlssecret` / `helm-common.pvc` (no
resource is rendered), but the Deployment/StatefulSet/etc. still mounts them
by name via `helm-common.mountConfigMap` / `helm-common.mountSecret` (also
used for `tlsSecrets`) / `helm-common.mountVol`.

## Plain environment variables

`env` is a **list** of `{name, value}` pairs (Kubernetes' own
`EnvVar[]`), not a map — the most common mistake here is writing it as
a map, which renders fine and only fails later, at apply time, when the
Kubernetes API rejects the type:

```yaml
env:
  - name: LOG_LEVEL
    value: info
  - name: PORT
    value: "8080"
```

## Template reference

| Template | Kind | Notes |
|---|---|---|
| `helm-common.component` | *(dispatcher)* | the default multi-app entry point — called automatically by this chart's own `templates/render.yaml`, you don't call it yourself |
| `helm-common.app` | *(dispatcher)* | simpler, coarser-grained alternative to Component; needs one wrapper template if chosen, since it isn't wired into `render.yaml` |
| `helm-common.sharedResource` | *(dispatcher)* | a ConfigMap/Secret/PVC mounted by several component instances, declared once — also wired into `render.yaml` |
| `helm-common.deployment` | Deployment | |
| `helm-common.statefulset` | StatefulSet | `statefulset.volumeClaimTemplates` for per-replica storage |
| `helm-common.job` | Job | set root `restartPolicy: Never\|OnFailure` in values |
| `helm-common.cronjob` | CronJob | same `restartPolicy` requirement |
| `helm-common.configmap` | ConfigMap(s) | one per `configMaps[].create: true` |
| `helm-common.secret` | Secret(s) | one per `secrets[].create: true` |
| `helm-common.tlssecret` | Secret(s), `type: kubernetes.io/tls` | one per `tlsSecrets[].create: true`, mounted via the same mechanism as `secrets` |
| `helm-common.pvc` | PersistentVolumeClaim(s) | one per `persistence[].create: true` |
| `helm-common.service` | Service | |
| `helm-common.route` | Route (OpenShift) | points at the Service above |
| `helm-common.ingress` | Ingress | points at the Service above; `paths[].port` may be a name or a number |
| `helm-common.hpa` | HorizontalPodAutoscaler | targets Deployment or StatefulSet; mutually exclusive with `keda` |
| `helm-common.keda` | ScaledObject (KEDA) | targets Deployment or StatefulSet; mutually exclusive with `hpa` |
| `helm-common.probes` | *(partial)* | liveness/readiness/startup, included inside a container |
| `helm-common.pod` | *(partial)* | full PodTemplateSpec, shared by all four workloads |
| `helm-common.container` | *(partial)* | the main container |
| `helm-common.initContainer` | *(partial)* | one init container, from `initContainers[]` |
| `helm-common.mountVol.*` / `.mountConfigMap.*` / `.mountSecret.*` | *(partials)* | `.volume` + `.mount` halves for each source type |

## Testing changes

```bash
# Default zero-template-file pattern (components: + sharedResources)
cd examples/umbrella-example
helm dependency update .
helm template acme-platform .

# Wrapper-template pattern, every workload type
cd examples/sample-app
helm dependency update .
helm template test .                          # Deployment + HPA + Ingress + Route path
helm template test . -f values-statefulset.yaml
helm template test . -f values-job.yaml
helm template test . -f values-cronjob.yaml
helm template test . -f values-keda.yaml       # Deployment + KEDA ScaledObject
```
