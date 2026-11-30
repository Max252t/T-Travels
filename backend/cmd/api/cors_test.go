package main

import (
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
)

const (
	flutterDevOrigin = "http://localhost:5173"
	flutterWebOrigin = "https://flutter.example.test"
)

func TestParseCORSOrigins(t *testing.T) {
	origins, err := parseCORSOrigins(flutterDevOrigin + ", " + flutterWebOrigin)
	if err != nil || len(origins) != 2 {
		t.Fatalf("expected two allowed origins, got %v (%v)", origins, err)
	}
	for _, origin := range []string{flutterDevOrigin, flutterWebOrigin} {
		if _, ok := origins[origin]; !ok {
			t.Fatalf("missing origin %q", origin)
		}
	}
	for _, invalid := range []string{"*", "null", "ftp://flutter.example.test", flutterWebOrigin + "/", flutterWebOrigin + "?q=1", "https://user@flutter.example.test", "https://*.example.test"} {
		if _, err := parseCORSOrigins(invalid); err == nil {
			t.Errorf("accepted invalid origin %q", invalid)
		}
	}
}

func TestAPICORS(t *testing.T) {
	router := withAPICORS(newRouter(nil, nil), map[string]struct{}{flutterDevOrigin: {}, flutterWebOrigin: {}})
	tests := []struct {
		name, method, path, origin, requestedMethod, requestedHeaders string
		status                                                        int
		allowed                                                       bool
	}{
		{"login preflight", "OPTIONS", "/api/v1/auth/login", flutterDevOrigin, "POST", "content-type", 204, true},
		{"protected preflight", "OPTIONS", "/api/v1/users/me/avatar", flutterWebOrigin, "PUT", "authorization, content-type, idempotency-key", 204, true},
		{"foreign origin", "OPTIONS", "/api/v1/auth/login", "https://other.example.test", "POST", "content-type", 403, false},
		{"unsupported method", "OPTIONS", "/api/v1/auth/login", flutterDevOrigin, "TRACE", "", 403, false},
		{"unsupported header", "OPTIONS", "/api/v1/auth/login", flutterDevOrigin, "POST", "x-unexpected", 403, false},
		{"unauthorized API request", "GET", "/api/v1/users/me", flutterDevOrigin, "", "", 401, true},
		{"foreign API request", "GET", "/api/v1/users/me", "https://other.example.test", "", "", 401, false},
		{"native API request", "GET", "/api/v1/users/me", "", "", "", 401, false},
		{"unknown API path", "GET", "/api/v1/missing", flutterDevOrigin, "", "", 404, true},
		{"health endpoint", "GET", "/healthz", flutterDevOrigin, "", "", 200, false},
		{"similar prefix outside API", "OPTIONS", "/api/v10/auth/login", flutterDevOrigin, "POST", "content-type", 404, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := httptest.NewRequest(test.method, test.path, nil)
			if test.origin != "" {
				request.Header.Set("Origin", test.origin)
			}
			if test.requestedMethod != "" {
				request.Header.Set("Access-Control-Request-Method", test.requestedMethod)
			}
			if test.requestedHeaders != "" {
				request.Header.Set("Access-Control-Request-Headers", test.requestedHeaders)
			}
			response := httptest.NewRecorder()
			router.ServeHTTP(response, request)
			if response.Code != test.status {
				t.Fatalf("status %d, want %d: %s", response.Code, test.status, response.Body)
			}
			header := response.Header()
			if !test.allowed {
				for name := range header {
					if strings.HasPrefix(name, "Access-Control-") {
						t.Errorf("unexpected %s on response", name)
					}
				}
				return
			}
			if header.Get("Access-Control-Allow-Origin") != test.origin || !slices.Contains(header.Values("Vary"), "Origin") ||
				header.Get("Access-Control-Allow-Credentials") != "" {
				t.Fatalf("incorrect CORS response: %v", header)
			}
			if test.method != http.MethodOptions {
				if header.Get("Access-Control-Expose-Headers") != snapshotRevisionHeader {
					t.Fatal("snapshot revision is not exposed")
				}
				return
			}
			if header.Get("Access-Control-Allow-Methods") != "GET, POST, PATCH, PUT, DELETE" ||
				header.Get("Access-Control-Allow-Headers") != "Authorization, Content-Type, Idempotency-Key" ||
				!slices.Contains(header.Values("Vary"), "Access-Control-Request-Method") ||
				!slices.Contains(header.Values("Vary"), "Access-Control-Request-Headers") || response.Body.Len() != 0 {
				t.Fatalf("incorrect preflight response: %v, body %q", header, response.Body)
			}
		})
	}
}
