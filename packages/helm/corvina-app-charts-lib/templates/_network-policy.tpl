{{/*
NetworkPolicy of one workload, adapted from corvina-k8s corvina-common.networkPolicy.

  {{ include "corvina-app-charts-lib.networkPolicy" (dict "context" $ "workload" "service" "podLabels" (dict "app" "service") "spec" $spec) }}

  workload   name of the policy (<workload>-netpol) and key of its overrides in .Values.networkPolicy.<workload>
  podLabels  labels of the selected pods
  spec       defaults of the workload, merged with .Values.networkPolicy.<workload>:
    dns               egress to the cluster DNS on port 53, true by default; the metadata server stays closed
    peers             egress to pods: [{name, podLabels, namespace, ports}]; no ports means every port
    apiServer         egress to the Kubernetes API (.Values.networkPolicy.apiServer.cidr)
    telemetry         egress to the OpenTelemetry collector agents (.Values.networkPolicy.telemetry) on 4317 and 4318,
                      when .Values.telemetry.enabled
    internetPorts     egress to the public internet: 0.0.0.0/0 except .Values.networkPolicy.privateCidrs, and on the same
                      ports to the gateways of this cluster (networkPolicy.inClusterGateways): a public host it serves
                      is short-circuited to their pods, private addresses
    anywherePorts     egress to any address, private ones included
    workloadIdentity  egress to the GKE metadata server, for pods using workload identity
    from              ingress from pods or addresses: [{name, podLabels, namespace, cidr, ports}]; namespaceSelector
                      and podSelector, raw, instead of namespace and podLabels
    metricsPorts      ingress from prometheus
    extraPeers, extraFrom, extraEgress, extraIngress  additions from the values (the last two raw rules)
Peers are lists, or maps keyed by name: a map merges across values files (e.g. values.minikube.yaml adds a peer
without repeating the chart ones), a list replaces. Ports are the container ports of the destination pods: numbers,
names, or {port, endPort} ranges.
*/}}
{{- define "corvina-app-charts-lib.networkPolicy" -}}
{{- $ := .context -}}
{{- include "corvina-app-charts-lib.requireDefaults" $ -}}
{{- $np := $.Values.networkPolicy -}}
{{- $spec := mergeOverwrite (deepCopy .spec) (deepCopy (index $np .workload | default dict)) -}}
{{- $egress := list -}}
{{- if ne (toString $spec.dns) "false" }}
{{- $egress = append $egress (dict
  "to" (list (dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" "kube-system"))) (dict "ipBlock" (dict "cidr" "169.254.0.0/16")))
  "ports" (list (dict "port" 53 "protocol" "UDP") (dict "port" 53 "protocol" "TCP"))) }}
{{- end }}
{{- range concat (include "corvina-app-charts-lib.networkPolicy.peerList" $spec.peers | fromYamlArray) (include "corvina-app-charts-lib.networkPolicy.peerList" $spec.extraPeers | fromYamlArray) }}
{{- $egress = append $egress (include "corvina-app-charts-lib.networkPolicy.peerRule" (dict "peer" . "direction" "to") | fromYaml) }}
{{- end }}
{{- if $spec.apiServer }}
{{- $egress = append $egress (dict
  "to" (list (dict "ipBlock" (dict "cidr" ($np.apiServer.cidr | required "networkPolicy.apiServer.cidr is required (kubeApiServerCidr of the environment)"))))
  "ports" (list (dict "port" $np.apiServer.port "protocol" "TCP"))) }}
{{- end }}
{{- if and $spec.telemetry (include "corvina-app-charts-lib.telemetryEnabled" $) }}
{{- /* port numbers: the agent pods may not name them */}}
{{- $egress = append $egress (include "corvina-app-charts-lib.networkPolicy.peerRule" (dict "peer" (merge (dict "ports" (list 4317 4318)) $np.telemetry) "direction" "to") | fromYaml) }}
{{- end }}
{{- with $spec.internetPorts }}
{{- $egress = append $egress (dict
  "to" (list (dict "ipBlock" (dict "cidr" "0.0.0.0/0" "except" $np.privateCidrs)))
  "ports" (include "corvina-app-charts-lib.networkPolicy.ports" . | fromYamlArray)) }}
{{- if dig "inClusterGateways" "enabled" false $np }}
{{- $egress = append $egress (dict
  "to" (include "corvina-app-charts-lib.networkPolicy.inClusterGatewayPeers" $ | fromYamlArray)
  "ports" (include "corvina-app-charts-lib.networkPolicy.ports" . | fromYamlArray)) }}
{{- end }}
{{- end }}
{{- with $spec.anywherePorts }}
{{- $egress = append $egress (dict "to" (list (dict "ipBlock" (dict "cidr" "0.0.0.0/0"))) "ports" (include "corvina-app-charts-lib.networkPolicy.ports" . | fromYamlArray)) }}
{{- end }}
{{- if $spec.workloadIdentity }}
{{- /* the GKE metadata server answers on 169.254.169.254:80, served by gke-metadata-server on 169.254.169.252:988 */}}
{{- $egress = append $egress (dict "to" (list (dict "ipBlock" (dict "cidr" "169.254.169.254/32"))) "ports" (list (dict "port" 80 "protocol" "TCP"))) }}
{{- $egress = append $egress (dict "to" (list (dict "ipBlock" (dict "cidr" "169.254.169.252/32"))) "ports" (list (dict "port" 988 "protocol" "TCP"))) }}
{{- end }}
{{- $egress = concat $egress ($spec.extraEgress | default list) }}
{{- $ingress := list -}}
{{- range concat (include "corvina-app-charts-lib.networkPolicy.peerList" $spec.from | fromYamlArray) (include "corvina-app-charts-lib.networkPolicy.peerList" $spec.extraFrom | fromYamlArray) }}
{{- $ingress = append $ingress (include "corvina-app-charts-lib.networkPolicy.peerRule" (dict "peer" . "direction" "from") | fromYaml) }}
{{- end }}
{{- with $spec.metricsPorts }}
{{- $ingress = append $ingress (include "corvina-app-charts-lib.networkPolicy.peerRule" (dict "peer" (merge (dict "ports" .) $np.prometheus) "direction" "from") | fromYaml) }}
{{- end }}
{{- $ingress = concat $ingress ($spec.extraIngress | default list) }}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ .workload }}-netpol
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "corvina-app-charts-lib.labels" $ | nindent 4 }}
spec:
  podSelector:
    matchLabels:
      {{- toYaml .podLabels | nindent 6 }}
  policyTypes:
    - Ingress
    - Egress
  ingress:
    {{- if $ingress }}
    {{- toYaml $ingress | nindent 4 }}
    {{- else }} []
    {{- end }}
  egress:
    {{- if $egress }}
    {{- toYaml $egress | nindent 4 }}
    {{- else }} []
    {{- end }}
{{- end }}

{{- /* rule of a peer: {"peer": {podLabels, namespace, cidr, ports}, "direction": "to"|"from"} */}}
{{- define "corvina-app-charts-lib.networkPolicy.peerRule" -}}
{{- $peer := .peer -}}
{{- $selector := dict -}}
{{- if $peer.cidr }}
{{- $_ := set $selector "ipBlock" (dict "cidr" $peer.cidr) }}
{{- else }}
{{- $_ := set $selector "podSelector" ($peer.podSelector | default (dict "matchLabels" ($peer.podLabels | default dict))) }}
{{- with $peer.namespace }}
{{- $_ := set $selector "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" .)) }}
{{- end }}
{{- with $peer.namespaceSelector }}
{{- $_ := set $selector "namespaceSelector" . }}
{{- end }}
{{- end }}
{{- $rule := dict .direction (list $selector) }}
{{- with $peer.ports }}
{{- $_ := set $rule "ports" (include "corvina-app-charts-lib.networkPolicy.ports" . | fromYamlArray) }}
{{- end }}
{{- toYaml $rule }}
{{- end }}

{{/*
Gateways of this cluster, as `to` peers: the public LoadBalancer IP of a host the cluster serves (an app,
<app>.<domain>, or the platform, auth.<domain>...) is short-circuited to the gateway pods inside the cluster, private
addresses that the internet rules leave out. The istio and Gateway API gateways of the app namespaces and of the
platform namespace, as corvina-k8s does (notification networkPolicy.appGateways).
Values: networkPolicy.inClusterGateways.{appNamespaceLabel, podSelectors}, networkPolicy.platform.coreNamespace
*/}}
{{- define "corvina-app-charts-lib.networkPolicy.inClusterGatewayPeers" -}}
{{- $np := .Values.networkPolicy -}}
{{- $peers := list -}}
{{- range $podSelector := $np.inClusterGateways.podSelectors }}
{{- range $namespaceSelector := include "corvina-app-charts-lib.networkPolicy.inClusterNamespaces" $ | fromYamlArray }}
{{- $peers = append $peers (dict "namespaceSelector" $namespaceSelector "podSelector" $podSelector) }}
{{- end }}
{{- end }}
{{- toYaml $peers }}
{{- end }}

{{- /* namespace selectors of the app namespaces and of the platform namespace */}}
{{- define "corvina-app-charts-lib.networkPolicy.inClusterNamespaces" -}}
{{- $np := .Values.networkPolicy -}}
{{- toYaml (list
  (dict "matchExpressions" (list (dict "key" $np.inClusterGateways.appNamespaceLabel "operator" "Exists")))
  (dict "matchLabels" (dict "kubernetes.io/metadata.name" $np.platform.coreNamespace))) }}
{{- end }}

{{- /* TCP ports: numbers, names or {port, endPort} */}}
{{- define "corvina-app-charts-lib.networkPolicy.ports" -}}
{{- $ports := list -}}
{{- range . }}
{{- if kindIs "map" . }}
{{- $ports = append $ports (merge (dict "protocol" "TCP") .) }}
{{- else }}
{{- $ports = append $ports (dict "port" . "protocol" "TCP") }}
{{- end }}
{{- end }}
{{- toYaml $ports }}
{{- end }}

{{- /* peers as a list: a list stays as it is, a map becomes the list of its values named by their keys */}}
{{- define "corvina-app-charts-lib.networkPolicy.peerList" -}}
{{- if kindIs "map" . }}
{{- $peers := list }}
{{- range $name := keys . | sortAlpha }}
{{- $peers = append $peers (merge (dict "name" $name) (index $ $name)) }}
{{- end }}
{{- toYaml $peers }}
{{- else }}
{{- toYaml (. | default list) }}
{{- end }}
{{- end }}

{{/*
Policies of the app workloads: frontends and backends (corvina-app-charts-lib.frontend / .backend), migrator
*/}}
{{- define "corvina-app-charts-lib.networkPolicy.gatewayPeer" -}}
name: istio-gateway
podLabels:
  gateway.networking.k8s.io/gateway-name: {{ include "corvina-app-charts-lib.gatewayName" . }}
{{- end }}

{{- define "corvina-app-charts-lib.networkPolicy.dataPeers" -}}
- name: postgresql
  podLabels:
    app.kubernetes.io/instance: {{ .Release.Name }}
    app.kubernetes.io/name: postgresql
  ports: [5432]
{{- if include "corvina-app-charts-lib.redisEnabled" . }}
- name: redis
  podLabels:
    app.kubernetes.io/instance: {{ .Release.Name }}
    app.kubernetes.io/name: redis
  ports: [6379]
{{- end }}
{{- end }}

{{- define "corvina-app-charts-lib.networkPolicy.app" -}}
{{ include "corvina-app-charts-lib.networkPolicy.frontend" (dict "context" .) }}
{{- end }}

{{/*
Policy of a frontend workload: ingress from the istio gateway only, no egress
Usage: {{ include "corvina-app-charts-lib.networkPolicy.frontend" (dict "context" $ "name" "app-managed") }}
  name  the frontend name (default app): pods labelled app: <name>, overrides in .Values.networkPolicy.<name>
*/}}
{{- define "corvina-app-charts-lib.networkPolicy.frontend" -}}
{{- $ := .context }}
{{- $name := .name | default "app" }}
{{- $gateway := include "corvina-app-charts-lib.networkPolicy.gatewayPeer" $ | fromYaml }}
{{- $spec := dict "dns" false "from" (list (merge (dict "ports" (list 8080)) $gateway)) }}
{{- include "corvina-app-charts-lib.networkPolicy" (dict "context" $ "workload" $name "podLabels" (dict "app" $name) "spec" $spec) }}
{{- end }}

{{- define "corvina-app-charts-lib.networkPolicy.service" -}}
{{ include "corvina-app-charts-lib.networkPolicy.backend" (dict "context" .) }}
{{- end }}

{{/*
Policy of a backend workload: ingress from the istio gateway; egress to DNS, postgresql, redis, rabbitmq, the
Kubernetes API, the public internet on 443, the OpenTelemetry collector with telemetry.enabled, the metadata server with a workload identity link of <name>-sa, and
.Values.networkPolicy.corvinaIngress when set (minikube, where the Corvina hosts resolve to the in-cluster ingress)
Usage: {{ include "corvina-app-charts-lib.networkPolicy.backend" (dict "context" $ "name" "service-managed") }}
  name  the backend name (default service): pods labelled app: <name>, overrides in .Values.networkPolicy.<name>
*/}}
{{- define "corvina-app-charts-lib.networkPolicy.backend" -}}
{{- $ := .context }}
{{- $name := .name | default "service" }}
{{- $np := $.Values.networkPolicy }}
{{- $gateway := include "corvina-app-charts-lib.networkPolicy.gatewayPeer" $ | fromYaml }}
{{- $peers := include "corvina-app-charts-lib.networkPolicy.dataPeers" $ | fromYamlArray }}
{{- if include "corvina-app-charts-lib.rabbitmqEnabled" $ }}
{{- $peers = append $peers (dict "name" "rabbitmq" "podLabels" (dict "app.kubernetes.io/name" $.Values.rabbitmq.clusterName) "ports" (list 5672 5552 15672)) }}
{{- end }}
{{- with $np.corvinaIngress }}
{{- $peers = append $peers (merge (dict "name" "corvina-ingress") .) }}
{{- end }}
{{- $spec := dict
  "from" (list (merge (dict "ports" (list 3000)) $gateway))
  "peers" $peers
  "apiServer" true
  "telemetry" true
  "internetPorts" (list 443)
  "workloadIdentity" (not (empty (dig "gcpSaLinks" (printf "%s-sa" $name) "" ($.Values.workloadIdentity | default dict))))
}}
{{- include "corvina-app-charts-lib.networkPolicy" (dict "context" $ "workload" $name "podLabels" (dict "app" $name) "spec" $spec) }}
{{- end }}

{{- define "corvina-app-charts-lib.networkPolicy.migrator" -}}
{{- $spec := dict
  "peers" (include "corvina-app-charts-lib.networkPolicy.dataPeers" . | fromYamlArray)
  "apiServer" true
  "workloadIdentity" (not (empty (dig "gcpSaLinks" "migrator-sa" "" (.Values.workloadIdentity | default dict))))
}}
{{- include "corvina-app-charts-lib.networkPolicy" (dict "context" . "workload" "migrator" "podLabels" (dict "app" "migrator") "spec" $spec) }}
{{- end }}

{{/*
Policies of the infrastructure pods of the namespace: istio gateway, istiod, rabbitmq
*/}}
{{- define "corvina-app-charts-lib.networkPolicy.gateway" -}}
{{- $gateway := include "corvina-app-charts-lib.networkPolicy.gatewayPeer" . | fromYaml }}
{{- $platform := .Values.networkPolicy.platform }}
{{- /* the generated gateway pod listens on the port of the listener */}}
{{- $listenerPort := .Values.gateway.port }}
{{- $from := list
    (dict "name" "clients" "cidr" "0.0.0.0/0" "ports" (list $listenerPort))
    (dict "name" "device-ext-authz" "namespace" $platform.coreNamespace "podLabels" $platform.deviceExtAuthzLabels "ports" (list $listenerPort)) }}
{{- /* the pods of this cluster calling the app host: its public LoadBalancer IP is short-circuited to this gateway,
and an ipBlock doesn't match pods on every network plugin (inClusterGateways in the backend policies) */}}
{{- if dig "inClusterGateways" "enabled" false .Values.networkPolicy }}
{{- range $i, $namespaceSelector := include "corvina-app-charts-lib.networkPolicy.inClusterNamespaces" . | fromYamlArray }}
{{- $from = append $from (dict "name" (printf "in-cluster-%d" $i) "namespaceSelector" $namespaceSelector "ports" (list $listenerPort)) }}
{{- end }}
{{- end }}
{{- $spec := dict
  "from" $from
  "metricsPorts" (list 15090 15020)
  "peers" (list
    (dict "name" "frontend" "podLabels" (dict "app" "app") "ports" (list 8080))
    (dict "name" "backend" "podLabels" (dict "app" "service") "ports" (list 3000))
    (dict "name" "istiod" "podLabels" (dict "app" "istiod" "istio.io/rev" .Release.Name) "ports" (list 15012)))
}}
{{- include "corvina-app-charts-lib.networkPolicy" (dict "context" . "workload" "gateway" "podLabels" $gateway.podLabels "spec" $spec) }}
{{- end }}

{{- /* The API server calls the injection and validation webhooks (15017) from the control plane CIDR or, on GKE,
through the konnectivity-agent pods of kube-system: from those pod IPs, not the control plane CIDR */}}
{{- define "corvina-app-charts-lib.networkPolicy.istiod" -}}
{{- $gateway := include "corvina-app-charts-lib.networkPolicy.gatewayPeer" . | fromYaml }}
{{- $apiServer := .Values.networkPolicy.apiServer }}
{{- $spec := dict
  "from" (list
    (merge (dict "ports" (list 15012)) $gateway)
    (dict "name" "validation-webhook" "cidr" ($apiServer.cidr | default "") "ports" (list 15017))
    (dict "name" "webhook-konnectivity" "namespace" "kube-system" "podLabels" (dict "k8s-app" "konnectivity-agent") "ports" (list 15017)))
  "metricsPorts" (list 15014)
  "apiServer" true
}}
{{- include "corvina-app-charts-lib.networkPolicy" (dict "context" . "workload" "istiod" "podLabels" (dict "app" "istiod" "istio.io/rev" .Release.Name) "spec" $spec) }}
{{- end }}

{{- define "corvina-app-charts-lib.networkPolicy.rabbitmq" -}}
{{- if include "corvina-app-charts-lib.rabbitmqEnabled" . }}
{{- $cluster := dict "app.kubernetes.io/name" .Values.rabbitmq.clusterName }}
{{- $platform := .Values.networkPolicy.platform }}
{{- $spec := dict
  "from" (list
    (dict "name" "backend" "podLabels" (dict "app" "service") "ports" (list 5672 5552 15672))
    (dict "name" "stasher" "podLabels" (dict "app.kubernetes.io/name" "stasher") "ports" (list 5672 5552))
    (dict "name" "operators" "namespace" $platform.rabbitmqOperatorNamespace "ports" (list 15672))
    (dict "name" "peers" "podLabels" $cluster))
  "metricsPorts" (list 15692)
  "peers" (list (dict "name" "peers" "podLabels" $cluster))
  "apiServer" true
}}
{{- include "corvina-app-charts-lib.networkPolicy" (dict "context" . "workload" "rabbitmq" "podLabels" $cluster "spec" $spec) }}
{{- end }}
{{- end }}
