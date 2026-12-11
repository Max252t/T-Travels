package main

import (
	"errors"
	"net/http"
	"net/url"
	"strings"
)

const (
	corsAllowedMethods = "GET, POST, PATCH, PUT, DELETE"
	corsAllowedHeaders = "Authorization, Content-Type, Idempotency-Key"
)

func parseCORSOrigins(raw string) (map[string]struct{}, error) {
	origins := make(map[string]struct{})
	if strings.TrimSpace(raw) == "" {
		return origins, nil
	}
	for _, value := range strings.Split(raw, ",") {
		origin := strings.TrimSpace(value)
		parsed, err := url.Parse(origin)
		if err != nil || (parsed.Scheme != "http" && parsed.Scheme != "https") ||
			parsed.Hostname() == "" || origin != parsed.Scheme+"://"+parsed.Host ||
			parsed.User != nil || strings.Contains(origin, "*") {
			return nil, errors.New("CORS_ALLOWED_ORIGINS must contain comma-separated HTTP(S) origins without paths or wildcards")
		}
		origins[origin] = struct{}{}
	}
	return origins, nil
}

func withAPICORS(next http.Handler, origins map[string]struct{}) http.Handler {
	if len(origins) == 0 {
		return next
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/v1" && !strings.HasPrefix(r.URL.Path, "/api/v1/") {
			next.ServeHTTP(w, r)
			return
		}
		header := w.Header()
		header.Add("Vary", "Origin")
		requestedMethod := r.Header.Get("Access-Control-Request-Method")
		if r.Method == http.MethodOptions {
			header.Add("Vary", "Access-Control-Request-Method")
			header.Add("Vary", "Access-Control-Request-Headers")
		}
		origin := r.Header.Get("Origin")
		_, allowed := origins[origin]
		allowed = allowed && len(r.Header.Values("Origin")) == 1
		if r.Method == http.MethodOptions && origin != "" && requestedMethod != "" {
			if !allowed || !allowedPreflight(requestedMethod, r.Header.Values("Access-Control-Request-Headers")) {
				w.WriteHeader(http.StatusForbidden)
				return
			}
			header.Set("Access-Control-Allow-Origin", origin)
			header.Set("Access-Control-Allow-Methods", corsAllowedMethods)
			header.Set("Access-Control-Allow-Headers", corsAllowedHeaders)
			w.WriteHeader(http.StatusNoContent)
			return
		}
		if allowed {
			header.Set("Access-Control-Allow-Origin", origin)
			header.Set("Access-Control-Expose-Headers", snapshotRevisionHeader)
		}
		next.ServeHTTP(w, r)
	})
}

func allowedPreflight(method string, headerLines []string) bool {
	switch method {
	case http.MethodGet, http.MethodPost, http.MethodPatch, http.MethodPut, http.MethodDelete:
	default:
		return false
	}
	for _, line := range headerLines {
		for _, name := range strings.Split(line, ",") {
			switch http.CanonicalHeaderKey(strings.TrimSpace(name)) {
			case "Authorization", "Content-Type", "Idempotency-Key":
			default:
				return false
			}
		}
	}
	return true
}
