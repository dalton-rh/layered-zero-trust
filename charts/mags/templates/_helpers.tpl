{{- define "mags.domain" -}}
{{- required "global.localClusterDomain is required (set by the pattern)" .Values.global.localClusterDomain -}}
{{- end -}}

{{- define "mags.trustDomain" -}}
{{- .Values.spiffe.trustDomain | default (include "mags.domain" .) -}}
{{- end -}}

{{- define "mags.oidcIssuer" -}}
{{- .Values.spiffe.oidcIssuer | default (printf "https://spire-spiffe-oidc-discovery-provider.%s" (include "mags.domain" .)) -}}
{{- end -}}

{{/* spiffe://<td>/ns/<ns>/sa/<sa> */}}
{{- define "mags.spiffeId" -}}
{{- printf "spiffe://%s/ns/%s/sa/%s" (include "mags.trustDomain" .root) .ns .sa -}}
{{- end -}}

{{- define "mags.image" -}}
{{- printf "%s/%s/%s:%s" .Values.images.registry .Values.namespaces.build .name .Values.images.tag -}}
{{- end -}}

{{/* Env shared by every MAGS Python service */}}
{{- define "mags.commonEnv" -}}
- name: MAGS_BACKEND
  value: mcp
- name: IDENTITY_MODE
  value: spiffe
- name: SPIFFE_ENDPOINT_SOCKET
  value: unix:///spiffe-workload-api/spire-agent.sock
- name: SPIRE_OIDC_ISSUER
  value: {{ include "mags.oidcIssuer" . | quote }}
- name: SPIFFE_TRUST_DOMAIN
  value: {{ include "mags.trustDomain" . | quote }}
- name: MAGS_AGENT_NAMESPACE
  value: {{ .Values.namespaces.agents }}
- name: MAGS_APP_NAMESPACE
  value: {{ .Values.namespaces.app }}
- name: TELEMETRY_MCP_URL
  value: http://telemetry-rag-mcp.{{ .Values.namespaces.tools }}.svc:8080/mcp
- name: BMS_MCP_URL
  value: http://bms-control-mcp.{{ .Values.namespaces.tools }}.svc:8080/mcp
- name: POD_NAMESPACE
  valueFrom: {fieldRef: {fieldPath: metadata.namespace}}
{{- end -}}

{{/* LLM settings: every caller authenticates to the gateway with its JWT-SVID */}}
{{- define "mags.llmEnv" -}}
- name: LLM_BASE_URL
  value: http://llm-gateway.{{ .Values.namespaces.gateway }}.svc:8080/v1
- name: LLM_AUTH
  value: spiffe
- name: LLM_AUDIENCE
  value: ai-gateway
- name: LLM_API_KEY
  value: EMPTY
- name: LLM_MODEL
  value: {{ .Values.llm.model | quote }}
{{- if .Values.llm.fastModel }}
- name: LLM_FAST_MODEL
  value: {{ .Values.llm.fastModel | quote }}
{{- end }}
{{- end -}}

{{/* SPIRE Workload API socket (the ONLY identity material a pod gets) */}}
{{- define "mags.spiffeVolume" -}}
- name: spiffe-workload-api
  csi:
    driver: csi.spiffe.io
    readOnly: true
{{- end -}}

{{- define "mags.spiffeMount" -}}
- name: spiffe-workload-api
  mountPath: /spiffe-workload-api
  readOnly: true
{{- end -}}

{{- define "mags.containerSecurity" -}}
allowPrivilegeEscalation: false
runAsNonRoot: true
capabilities:
  drop: ["ALL"]
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{- define "mags.probes" -}}
startupProbe:
  httpGet: {path: {{ .startup | default "/healthz" }}, port: 8080}
  periodSeconds: 5
  failureThreshold: 60
readinessProbe:
  httpGet: {path: {{ .ready | default "/readyz" }}, port: 8080}
  periodSeconds: 10
livenessProbe:
  httpGet: {path: /healthz, port: 8080}
  periodSeconds: 20
{{- end -}}

{{/* Keycloak issuer + who the orchestrator is in Keycloak (its SPIFFE ID, federated client) */}}
{{- define "mags.keycloakIssuer" -}}
https://keycloak.{{ include "mags.domain" . }}/realms/{{ .Values.keycloak.realm }}
{{- end -}}

{{- define "mags.keycloakEnv" -}}
{{- if .Values.keycloak.enabled }}
- name: KEYCLOAK_ISSUER
  value: {{ include "mags.keycloakIssuer" . | quote }}
- name: ORCHESTRATOR_CLIENT_ID
  value: {{ include "mags.spiffeId" (dict "root" . "ns" .Values.namespaces.app "sa" "orchestrator") | quote }}
{{- else }}
[]
{{- end }}
{{- end -}}

{{/* Keep MAGS off control-plane nodes: the API server and etcd need that node's CPU and disk */}}
{{- define "mags.placement" -}}
{{- if .Values.placement.avoidControlPlane }}
affinity:
  nodeAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      nodeSelectorTerms:
        - matchExpressions:
            - {key: node-role.kubernetes.io/control-plane, operator: DoesNotExist}
            - {key: node-role.kubernetes.io/master, operator: DoesNotExist}
{{- end }}
{{- end -}}
