{{/*
Expand the name of the chart.
*/}}
{{- define "otel-shop.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "otel-shop.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Common labels.
*/}}
{{- define "otel-shop.labels" -}}
helm.sh/chart: {{ include "otel-shop.chart" . }}
{{ include "otel-shop.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: otel-shop
{{- end }}

{{- define "otel-shop.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Selector labels. The component is added by the caller.
*/}}
{{- define "otel-shop.selectorLabels" -}}
app.kubernetes.io/name: {{ include "otel-shop.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Name of the service account.
*/}}
{{- define "otel-shop.serviceAccountName" -}}
{{- if .Values.app.serviceAccount.create }}
{{- default (include "otel-shop.fullname" .) .Values.app.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.app.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Endpoint the apps use to reach the collector.
*/}}
{{- define "otel-shop.otelEndpoint" -}}
{{- if .Values.otelCollector.enabled }}
{{- printf "http://%s-otel-collector:4317" (include "otel-shop.fullname" .) }}
{{- else }}
{{- .Values.app.otelEndpoint | default "http://otel-collector:4317" }}
{{- end }}
{{- end }}

{{/*
ConfigMap name for the app.
*/}}
{{- define "otel-shop.configMapName" -}}
{{- printf "%s-config" (include "otel-shop.fullname" .) }}
{{- end }}

{{/*
Secret name used by the payment service.
*/}}
{{- define "otel-shop.paymentSecretName" -}}
{{- if .Values.app.paymentSecret.create }}
{{- printf "%s-payment" (include "otel-shop.fullname" .) }}
{{- else }}
{{- .Values.app.paymentSecret.name }}
{{- end }}
{{- end }}
