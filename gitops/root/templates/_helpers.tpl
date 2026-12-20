{{- define "root.destination" -}}
server: https://kubernetes.default.svc
namespace: {{ . }}
{{- end }}
