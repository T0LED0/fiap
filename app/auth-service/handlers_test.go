package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestGenerateAndHashAPIKey(t *testing.T) {
	key, err := generateAPIKey()
	if err != nil {
		t.Fatalf("unexpected error generating API key: %v", err)
	}
	if !strings.HasPrefix(key, "tm_key_") {
		t.Fatalf("expected key with prefix tm_key_, got %q", key)
	}

	hash1 := hashAPIKey(key)
	hash2 := hashAPIKey(key)
	if len(hash1) != 64 {
		t.Fatalf("expected SHA-256 hex length 64, got %d", len(hash1))
	}
	if hash1 != hash2 {
		t.Fatalf("expected deterministic hash, got %q vs %q", hash1, hash2)
	}
}

func TestHealthHandler(t *testing.T) {
	app := &App{MasterKey: "test-master"}
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	rec := httptest.NewRecorder()

	app.healthHandler(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", rec.Code)
	}
	var body map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("invalid json response: %v", err)
	}
	if body["status"] != "ok" {
		t.Fatalf("expected status ok, got %q", body["status"])
	}
}

func TestValidateKeyHandlerMissingHeader(t *testing.T) {
	app := &App{MasterKey: "test-master"}
	req := httptest.NewRequest(http.MethodGet, "/validate", nil)
	rec := httptest.NewRecorder()

	app.validateKeyHandler(rec, req)

	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 Unauthorized, got %d", rec.Code)
	}
}

func TestMasterKeyAuthMiddleware(t *testing.T) {
	app := &App{MasterKey: "secret-master-key"}
	protected := app.masterKeyAuthMiddleware(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))

	reqForbidden := httptest.NewRequest(http.MethodPost, "/admin/keys", nil)
	reqForbidden.Header.Set("Authorization", "Bearer wrong-key")
	recForbidden := httptest.NewRecorder()
	protected.ServeHTTP(recForbidden, reqForbidden)
	if recForbidden.Code != http.StatusForbidden {
		t.Fatalf("expected 403 Forbidden, got %d", recForbidden.Code)
	}

	reqAllowed := httptest.NewRequest(http.MethodPost, "/admin/keys", nil)
	reqAllowed.Header.Set("Authorization", "Bearer secret-master-key")
	recAllowed := httptest.NewRecorder()
	protected.ServeHTTP(recAllowed, reqAllowed)
	if recAllowed.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", recAllowed.Code)
	}
}

func TestCreateKeyHandlerValidation(t *testing.T) {
	app := &App{MasterKey: "secret-master-key"}

	reqMethod := httptest.NewRequest(http.MethodGet, "/admin/keys", nil)
	recMethod := httptest.NewRecorder()
	app.createKeyHandler(recMethod, reqMethod)
	if recMethod.Code != http.StatusMethodNotAllowed {
		t.Fatalf("expected 405 Method Not Allowed, got %d", recMethod.Code)
	}

	reqEmptyName := httptest.NewRequest(http.MethodPost, "/admin/keys", strings.NewReader(`{"name":""}`))
	recEmptyName := httptest.NewRecorder()
	app.createKeyHandler(recEmptyName, reqEmptyName)
	if recEmptyName.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 Bad Request, got %d", recEmptyName.Code)
	}
}
