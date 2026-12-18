{{/*
OpenTelemetry of the backends: traces pushed over OTLP to the otel-collector agents of the cluster, which tail-sample
them into OpenObserve (corvina-k8s charts/observability). Values: .Values.telemetry, see values.yaml.
*/}}

{{- /* "true" when .Values.telemetry.enabled (also as a string, e.g. from helmfile state values) */}}
{{- define "corvina-app-charts-lib.telemetryEnabled" -}}
{{- if eq (toString (dig "enabled" false (.Values.telemetry | default dict))) "true" }}true{{ end }}
{{- end }}

{{/*
OTEL_* env vars of a container, read by the OpenTelemetry SDK; nothing when telemetry is off.
The same variables as corvina.telemetryEnv in corvina-k8s corvina-app, so that the apps and the platform services
show up alike in OpenObserve.
Usage, in a container env list:
  {{- include "corvina-app-charts-lib.telemetryEnv" (dict "context" $ "serviceName" "corvina-app-ota-worker") | nindent 12 }}
  serviceName  OTEL_SERVICE_NAME (default: the chart name, e.g. corvina-app-ota)
  version      service.version resource attribute (default .Values.service.tag)
*/}}
{{- define "corvina-app-charts-lib.telemetryEnv" -}}
{{- $ := .context -}}
{{- if include "corvina-app-charts-lib.telemetryEnabled" $ -}}
{{- $telemetry := $.Values.telemetry -}}
{{- /* k8s.*: the spans carry their namespace and pod whatever the collector sees of the connection, so that they
can be filtered by namespace as the Prometheus metrics are; the pod uid is the first pod_association rule of the
collector's k8sattributes, which adds the deployment, node and pod labels. $(VAR) expands the env vars above it */}}
{{- /* service.namespace: the app (appName, e.g. ota), to filter the traces of an app in OpenObserve, where every app and
the platform share one organization */}}
{{- $attributes := list
  (printf "service.namespace=%s" (include "corvina-app-charts-lib.appName" $))
  (printf "service.version=%v" (.version | default $.Values.service.tag))
  (printf "k8s.namespace.name=%s" $.Release.Namespace)
  "k8s.pod.name=$(OTEL_K8S_POD_NAME)"
  "k8s.pod.uid=$(OTEL_K8S_POD_UID)" -}}
{{- with $telemetry.environment }}
{{- $attributes = append $attributes (printf "deployment.environment.name=%s" .) -}}
{{- end }}
- name: OTEL_K8S_POD_NAME
  valueFrom:
    fieldRef:
      fieldPath: metadata.name
- name: OTEL_K8S_POD_UID
  valueFrom:
    fieldRef:
      fieldPath: metadata.uid
- name: OTEL_SERVICE_NAME
  value: {{ .serviceName | default $.Chart.Name | quote }}
- name: OTEL_RESOURCE_ATTRIBUTES
  value: {{ join "," $attributes | quote }}
- name: OTEL_EXPORTER_OTLP_ENDPOINT
  value: {{ $telemetry.endpoint | required "telemetry.endpoint is required with telemetry.enabled" | quote }}
- name: OTEL_EXPORTER_OTLP_PROTOCOL
  value: {{ $telemetry.protocol | default "grpc" | quote }}
- name: OTEL_TRACES_EXPORTER
  value: {{ $telemetry.tracesExporter | default "otlp" | quote }}
- name: OTEL_TRACES_SAMPLER
  value: {{ $telemetry.sampler | default "parentbased_always_on" | quote }}
{{- with $telemetry.samplerArg }}
- name: OTEL_TRACES_SAMPLER_ARG
  value: {{ . | quote }}
{{- end }}
- name: OTEL_METRICS_EXPORTER
  value: {{ $telemetry.metricsExporter | default "none" | quote }}
- name: OTEL_LOGS_EXPORTER
  value: {{ $telemetry.logsExporter | default "none" | quote }}
{{- end -}}
{{- end -}}
