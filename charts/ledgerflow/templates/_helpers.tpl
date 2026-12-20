{{- define "ledgerflow.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "ledgerflow.fullname" -}}
{{- if contains .Chart.Name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "ledgerflow.selectorLabels" -}}
app.kubernetes.io/name: {{ include "ledgerflow.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Server pods only. The migration Job shares the base labels (so NetworkPolicy
egress covers it) but must never land behind a Service, a PDB or the HPA.
*/}}
{{- define "ledgerflow.serverSelectorLabels" -}}
{{ include "ledgerflow.selectorLabels" . }}
app.kubernetes.io/component: server
{{- end }}

{{- define "ledgerflow.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{ include "ledgerflow.selectorLabels" . }}
app.kubernetes.io/version: {{ include "ledgerflow.tag" . | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: ledgerflow
{{- end }}

{{- define "ledgerflow.tag" -}}
{{- default .Chart.AppVersion .Values.image.tag | trunc 63 }}
{{- end }}

{{- define "ledgerflow.image" -}}
{{- if .Values.image.digest }}
{{- printf "%s:%s@%s" .Values.image.repository (include "ledgerflow.tag" .) .Values.image.digest }}
{{- else }}
{{- printf "%s:%s" .Values.image.repository (include "ledgerflow.tag" .) }}
{{- end }}
{{- end }}

{{- define "ledgerflow.secretName" -}}
{{- if .Values.externalSecrets.enabled }}
{{- include "ledgerflow.fullname" . }}
{{- else }}
{{- required "set existingSecret or enable externalSecrets: DATABASE_URL has to come from somewhere" .Values.existingSecret }}
{{- end }}
{{- end }}

{{- define "ledgerflow.workloadKind" -}}
{{- if .Values.rollout.enabled }}Rollout{{ else }}Deployment{{ end }}
{{- end }}

{{- define "ledgerflow.workloadAPIVersion" -}}
{{- if .Values.rollout.enabled }}argoproj.io/v1alpha1{{ else }}apps/v1{{ end }}
{{- end }}

{{/*
Environment shared by the server and the migration job, so the two can never
disagree about which database they talk to.
*/}}
{{- define "ledgerflow.env" -}}
- name: LOG_LEVEL
  value: {{ .Values.config.logLevel | quote }}
- name: DATABASE_URL
  valueFrom:
    secretKeyRef:
      name: {{ include "ledgerflow.secretName" . }}
      key: DATABASE_URL
{{- end }}

{{- define "ledgerflow.containerSecurityContext" -}}
{{- toYaml .Values.securityContext }}
{{- end }}

{{/*
Pod template for both the Deployment and the Rollout. The hash label differs:
Deployments stamp pod-template-hash, Rollouts stamp rollouts-pod-template-hash,
and topology spread has to key on the right one to spread each revision on its
own instead of counting old and new pods together.
*/}}
{{- define "ledgerflow.podTemplate" -}}
{{- $hashKey := ternary "rollouts-pod-template-hash" "pod-template-hash" .Values.rollout.enabled -}}
metadata:
  labels:
    {{- include "ledgerflow.labels" . | nindent 4 }}
    app.kubernetes.io/component: server
    {{- with .Values.podLabels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- if or .Values.podAnnotations .Values.config.riskLimitsJson }}
  annotations:
    {{- with .Values.config.riskLimitsJson }}
    # ledgerflow reads the file once at start; a new hash rolls the pods.
    checksum/risk-limits: {{ sha256sum . }}
    {{- end }}
    {{- with .Values.podAnnotations }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- end }}
spec:
  serviceAccountName: {{ include "ledgerflow.fullname" . }}
  automountServiceAccountToken: false
  enableServiceLinks: false
  terminationGracePeriodSeconds: {{ .Values.terminationGracePeriodSeconds }}
  {{- with .Values.priorityClassName }}
  priorityClassName: {{ . }}
  {{- end }}
  securityContext:
    {{- toYaml .Values.podSecurityContext | nindent 4 }}
  {{- with .Values.imagePullSecrets }}
  imagePullSecrets:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- if .Values.topologySpread.enabled }}
  topologySpreadConstraints:
    - maxSkew: 1
      topologyKey: topology.kubernetes.io/zone
      whenUnsatisfiable: DoNotSchedule
      # Without Honor, the nodes of a dead AZ still count as a domain and
      # the replacement pods would wait for that AZ to come back.
      nodeTaintsPolicy: Honor
      labelSelector:
        matchLabels:
          {{- include "ledgerflow.serverSelectorLabels" . | nindent 10 }}
      matchLabelKeys:
        - {{ $hashKey }}
    - maxSkew: 1
      topologyKey: kubernetes.io/hostname
      whenUnsatisfiable: ScheduleAnyway
      labelSelector:
        matchLabels:
          {{- include "ledgerflow.serverSelectorLabels" . | nindent 10 }}
      matchLabelKeys:
        - {{ $hashKey }}
  {{- end }}
  {{- with .Values.nodeSelector }}
  nodeSelector:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .Values.tolerations }}
  tolerations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .Values.affinity }}
  affinity:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  containers:
    - name: ledgerflow
      image: {{ include "ledgerflow.image" . }}
      imagePullPolicy: {{ .Values.image.pullPolicy }}
      args: ["serve"]
      ports:
        - name: http
          containerPort: 8080
          protocol: TCP
      env:
        {{- include "ledgerflow.env" . | nindent 8 }}
        - name: PORT
          value: "8080"
        - name: AUTH_MODE
          value: {{ .Values.config.authMode | quote }}
        - name: SETTLEMENT_SHARDS
          value: {{ .Values.config.settlementShards | quote }}
        {{- with .Values.config.rateLimit }}
        {{- if gt (float64 .rps) 0.0 }}
        - name: RATE_LIMIT_RPS
          value: {{ .rps | quote }}
        {{- if gt (int .burst) 0 }}
        - name: RATE_LIMIT_BURST
          value: {{ .burst | quote }}
        {{- end }}
        {{- end }}
        {{- end }}
        {{- if .Values.config.riskLimitsJson }}
        - name: RISK_LIMITS_FILE
          value: /etc/ledgerflow/risk-limits.json
        {{- end }}
        {{- with .Values.config.tracing.endpoint }}
        - name: OTEL_EXPORTER_OTLP_ENDPOINT
          value: {{ . | quote }}
        {{- end }}
        {{- range $name, $value := .Values.config.tracing.env }}
        - name: {{ $name }}
          value: {{ $value | quote }}
        {{- end }}
        {{- /*
        Both or neither: ledgerflow refuses to start with WEBHOOK_URL and no
        WEBHOOK_SECRET, so the secret is only referenced when a URL is set, and
        then a Secret without the key stops the pod at creation instead.
        */}}
        {{- with .Values.config.webhookUrl }}
        - name: WEBHOOK_URL
          value: {{ . | quote }}
        - name: WEBHOOK_SECRET
          valueFrom:
            secretKeyRef:
              name: {{ include "ledgerflow.secretName" $ }}
              key: WEBHOOK_SECRET
        {{- end }}
      startupProbe:
        httpGet:
          path: /healthz
          port: http
        periodSeconds: {{ .Values.probes.startup.periodSeconds }}
        failureThreshold: {{ .Values.probes.startup.failureThreshold }}
      livenessProbe:
        httpGet:
          path: /healthz
          port: http
        periodSeconds: {{ .Values.probes.liveness.periodSeconds }}
        timeoutSeconds: {{ .Values.probes.liveness.timeoutSeconds }}
        failureThreshold: {{ .Values.probes.liveness.failureThreshold }}
      readinessProbe:
        httpGet:
          path: /readyz
          port: http
        periodSeconds: {{ .Values.probes.readiness.periodSeconds }}
        timeoutSeconds: {{ .Values.probes.readiness.timeoutSeconds }}
        failureThreshold: {{ .Values.probes.readiness.failureThreshold }}
      lifecycle:
        preStop:
          sleep:
            seconds: {{ .Values.preStopSleepSeconds }}
      resources:
        {{- toYaml .Values.resources | nindent 8 }}
      securityContext:
        {{- include "ledgerflow.containerSecurityContext" . | nindent 8 }}
      volumeMounts:
        - name: tmp
          mountPath: /tmp
        {{- if .Values.config.riskLimitsJson }}
        - name: config
          mountPath: /etc/ledgerflow
          readOnly: true
        {{- end }}
  volumes:
    - name: tmp
      emptyDir:
        sizeLimit: 64Mi
    {{- if .Values.config.riskLimitsJson }}
    - name: config
      configMap:
        name: {{ include "ledgerflow.fullname" . }}-config
    {{- end }}
{{- end }}
