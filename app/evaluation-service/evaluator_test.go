package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestGetDeterministicBucket(t *testing.T) {
	b1 := getDeterministicBucket("user-42dark-mode")
	b2 := getDeterministicBucket("user-42dark-mode")
	if b1 != b2 {
		t.Fatalf("expected deterministic bucket, got %d vs %d", b1, b2)
	}
	if b1 < 0 || b1 >= 100 {
		t.Fatalf("expected bucket in [0, 99], got %d", b1)
	}
}

func TestRunEvaluationLogic(t *testing.T) {
	app := &App{}

	if app.runEvaluationLogic(&CombinedFlagInfo{Flag: nil}, "user-1") {
		t.Fatal("expected false when flag is nil")
	}

	if app.runEvaluationLogic(&CombinedFlagInfo{Flag: &Flag{Name: "f1", IsEnabled: false}}, "user-1") {
		t.Fatal("expected false when flag is disabled")
	}

	if !app.runEvaluationLogic(&CombinedFlagInfo{Flag: &Flag{Name: "f1", IsEnabled: true}}, "user-1") {
		t.Fatal("expected true when flag is enabled and no targeting rule exists")
	}

	pct100 := &CombinedFlagInfo{
		Flag: &Flag{Name: "f1", IsEnabled: true},
		Rule: &TargetingRule{
			FlagName:  "f1",
			IsEnabled: true,
			Rules:     Rule{Type: "PERCENTAGE", Value: float64(100)},
		},
	}
	if !app.runEvaluationLogic(pct100, "user-1") {
		t.Fatal("expected true for 100% rollout")
	}

	pct0 := &CombinedFlagInfo{
		Flag: &Flag{Name: "f1", IsEnabled: true},
		Rule: &TargetingRule{
			FlagName:  "f1",
			IsEnabled: true,
			Rules:     Rule{Type: "PERCENTAGE", Value: float64(0)},
		},
	}
	if app.runEvaluationLogic(pct0, "user-1") {
		t.Fatal("expected false for 0% rollout")
	}
}

func TestHealthHandler(t *testing.T) {
	app := &App{}
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	rec := httptest.NewRecorder()

	app.healthHandler(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", rec.Code)
	}
}

func TestEvaluationHandlerMissingParams(t *testing.T) {
	app := &App{}
	req := httptest.NewRequest(http.MethodGet, "/evaluate?user_id=user-1", nil)
	rec := httptest.NewRecorder()

	app.evaluationHandler(rec, req)

	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 Bad Request, got %d", rec.Code)
	}
}

func TestEvaluationHandlerWithMockDownstreams(t *testing.T) {
	flagSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(Flag{ID: 1, Name: "dark-mode", IsEnabled: true})
	}))
	defer flagSrv.Close()

	ruleSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(TargetingRule{
			ID:        1,
			FlagName:  "dark-mode",
			IsEnabled: true,
			Rules:     Rule{Type: "PERCENTAGE", Value: float64(100)},
		})
	}))
	defer ruleSrv.Close()

	app := &App{
		HttpClient:          flagSrv.Client(),
		FlagServiceURL:      flagSrv.URL,
		TargetingServiceURL: ruleSrv.URL,
	}

	req := httptest.NewRequest(http.MethodGet, "/evaluate?user_id=u1&flag_name=dark-mode", nil)
	rec := httptest.NewRecorder()
	app.evaluationHandler(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", rec.Code)
	}

	var resp EvaluationResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("failed to decode response: %v", err)
	}
	if !resp.Result || resp.FlagName != "dark-mode" || resp.UserID != "u1" {
		t.Fatalf("unexpected evaluation response: %+v", resp)
	}
}
