// agreement_handlers_test.go —— App 协议管理接口(P5 合规,2027-01-02)全链路测试。
//
// 验证重点:RBAC(仅应急超管)、CSRF 链、建/改/发/删四动作的参数校验与
// 审计落库、上游 409(不可变裁决)错误归一透传。
package httpapi

import (
	"net/http"
	"strings"
	"testing"

	"github.com/gin-gonic/gin"
	"github.com/zyq-hfyc/pomoflow-next/services/admin-bff/internal/auth"
	"github.com/zyq-hfyc/pomoflow-next/services/admin-bff/internal/store"
)

// newAgreementsTestServer 应急超管 + 可控上游。
func newAgreementsTestServer(t *testing.T, upstreamStatus int,
	upstreamResponse string) (*gin.Engine, *fakeStore, *upstreamStub, *http.Cookie, *http.Cookie) {
	t.Helper()
	gin.SetMode(gin.TestMode)
	stub := newUpstreamStub(t, upstreamStatus, upstreamResponse)
	st := newFakeStore()
	sso := &fakeSSO{issuer: "https://sso.example.com", subject: "admin-1"}
	st.users[identityKey(sso.issuer, sso.subject)] = store.AdminUser{
		Issuer: sso.issuer, Subject: sso.subject, DisplayName: "Root Admin",
		Role: auth.RoleEmergencyAdmin, Status: "active",
	}
	cfg := testConfig()
	cfg.SyncServerURL = stub.server.URL
	cfg.InternalServiceToken = testServiceToken
	router, err := NewRouter(cfg, st, sso)
	if err != nil {
		t.Fatal(err)
	}
	session, csrf := login(t, router)
	return router, st, stub, session, csrf
}

func TestAgreementsDeniedWithoutPermission(t *testing.T) {
	// security_admin 没有 agreements:manage(precedent:releases:manage)
	router, _, _ := newAuthTestServer(t)
	session, _ := login(t, router)

	resp := requestWithBody(t, router, http.MethodGet, "/api/agreements", "", nil, session)
	if resp.Code != http.StatusForbidden {
		t.Fatalf("status=%d body=%s", resp.Code, resp.Body.String())
	}
	assertEqual(t, "error code", errorObject(t, resp)["code"], "FORBIDDEN")
}

func TestListAgreementsPassthrough(t *testing.T) {
	router, _, stub, session, _ := newAgreementsTestServer(t, http.StatusOK,
		`{"items": [{"id": "agr-1", "agreement_type": "privacy_policy", "version": 1,
		  "status": "published"}]}`)

	resp := requestWithBody(t, router, http.MethodGet, "/api/agreements", "", nil, session)
	if resp.Code != http.StatusOK {
		t.Fatalf("status=%d body=%s", resp.Code, resp.Body.String())
	}
	assertEqual(t, "upstream path", stub.path, "/internal/agreements")
	assertEqual(t, "service token header", stub.authHeader, "Bearer "+testServiceToken)
	items, ok := decodeBody(t, resp)["items"].([]any)
	if !ok || len(items) != 1 {
		t.Fatalf("items = %v", decodeBody(t, resp)["items"])
	}
}

func TestCreateAgreementValidationsAndAudit(t *testing.T) {
	router, st, stub, session, csrf := newAgreementsTestServer(t, http.StatusCreated,
		`{"id": "agr-1", "agreement_type": "privacy_policy", "version": 2, "status": "draft"}`)

	resp := postJSON(t, router, "/api/agreements",
		`{"agreement_type": "privacy_policy", "content_md": "# 隐私政策\n\n正文",
		  "title_en": "Privacy Policy", "content_md_en": "# Privacy Policy\n\nBody",
		  "reason": "合规初版"}`,
		session, csrf)
	if resp.Code != http.StatusCreated {
		t.Fatalf("create status=%d body=%s", resp.Code, resp.Body.String())
	}
	assertEqual(t, "upstream path", stub.path, "/internal/agreements")
	assertEqual(t, "upstream body has type",
		strings.Contains(stub.body, `"agreement_type":"privacy_policy"`), true)
	assertEqual(t, "upstream body has content",
		strings.Contains(stub.body, "隐私政策"), true)
	// 英文版字段透传(单版本双渲染)
	assertEqual(t, "upstream body has EN title",
		strings.Contains(stub.body, `"title_en":"Privacy Policy"`), true)
	assertEqual(t, "upstream body has EN content",
		strings.Contains(stub.body, "content_md_en"), true)

	last := st.audits[len(st.audits)-1]
	assertEqual(t, "audit module", last.Module, "agreements")
	assertEqual(t, "audit action", last.Action, "create")
	assertEqual(t, "audit target", last.TargetID, "privacy_policy")
	assertEqual(t, "audit result", last.Result, "ok")

	// 参数校验都在透传之前:上游不应被调用
	blankType := postJSON(t, router, "/api/agreements", `{"content_md": "x"}`, session, csrf)
	assertEqual(t, "blank type", blankType.Code, http.StatusBadRequest)
	assertEqual(t, "error code", errorObject(t, blankType)["code"], "AGREEMENT_TYPE_REQUIRED")

	blankContent := postJSON(t, router, "/api/agreements",
		`{"agreement_type": "privacy_policy", "content_md": "   "}`, session, csrf)
	assertEqual(t, "blank content", blankContent.Code, http.StatusBadRequest)
	assertEqual(t, "error code", errorObject(t, blankContent)["code"], "CONTENT_REQUIRED")

	assertEqual(t, "invalid bodies never reach upstream", stub.path, "/internal/agreements")
}

func TestAgreementWriteRequiresCSRF(t *testing.T) {
	router, _, stub, session, _ := newAgreementsTestServer(t, http.StatusOK, `{}`)

	noCSRF := requestWithBody(t, router, http.MethodPut, "/api/agreements/agr-1",
		`{"title": "x"}`, map[string]string{"Content-Type": "application/json"}, session)
	assertEqual(t, "missing csrf on update", noCSRF.Code, http.StatusForbidden)
	assertEqual(t, "error code", errorObject(t, noCSRF)["code"], "CSRF_REJECTED")

	noCSRFPublish := requestWithBody(t, router, http.MethodPost,
		"/api/agreements/agr-1/publish", `{}`,
		map[string]string{"Content-Type": "application/json"}, session)
	assertEqual(t, "missing csrf on publish", noCSRFPublish.Code, http.StatusForbidden)

	noCSRFDelete := requestWithBody(t, router, http.MethodDelete, "/api/agreements/agr-1",
		"", nil, session)
	assertEqual(t, "missing csrf on delete", noCSRFDelete.Code, http.StatusForbidden)

	assertEqual(t, "csrf failures never reach upstream", stub.path, "")
}

func TestUpdateAndPublishAgreementProxyAndAudit(t *testing.T) {
	router, st, stub, session, csrf := newAgreementsTestServer(t, http.StatusOK,
		`{"id": "agr-1", "agreement_type": "privacy_policy", "version": 1, "status": "published"}`)

	update := requestWithBody(t, router, http.MethodPut, "/api/agreements/agr-1",
		`{"content_md": "# 修订\n\n新版", "content_md_en": "# Revised\n\nNew body", "reason": "条款修订"}`,
		map[string]string{"Content-Type": "application/json", "X-CSRF-Token": csrf.Value},
		session, csrf)
	if update.Code != http.StatusOK {
		t.Fatalf("update status=%d body=%s", update.Code, update.Body.String())
	}
	assertEqual(t, "update path", stub.path, "/internal/agreements/agr-1")
	assertEqual(t, "update body has EN content",
		strings.Contains(stub.body, "content_md_en"), true)
	last := st.audits[len(st.audits)-1]
	assertEqual(t, "update audit action", last.Action, "update")
	assertEqual(t, "update audit result", last.Result, "ok")

	publish := postJSON(t, router, "/api/agreements/agr-1/publish",
		`{"reason": "提审前生效"}`, session, csrf)
	if publish.Code != http.StatusOK {
		t.Fatalf("publish status=%d body=%s", publish.Code, publish.Body.String())
	}
	assertEqual(t, "publish path", stub.path, "/internal/agreements/agr-1/publish")
	last = st.audits[len(st.audits)-1]
	assertEqual(t, "publish audit action", last.Action, "publish")
	assertEqual(t, "publish audit reason", last.Reason, "提审前生效")
	assertEqual(t, "publish audit result", last.Result, "ok")

	del := requestWithBody(t, router, http.MethodDelete, "/api/agreements/agr-1",
		`{"reason": "错建版本"}`, map[string]string{
			"Content-Type": "application/json", "X-CSRF-Token": csrf.Value,
		}, session, csrf)
	assertEqual(t, "delete status", del.Code, http.StatusOK)
	assertEqual(t, "delete path", stub.path, "/internal/agreements/agr-1")
	last = st.audits[len(st.audits)-1]
	assertEqual(t, "delete audit action", last.Action, "delete")
}

func TestAgreementUpstreamErrorIsNormalizedAndAudited(t *testing.T) {
	// 上游 409(published 不可改)原样透传,message 不被改写
	router, st, _, session, csrf := newAgreementsTestServer(t, http.StatusConflict,
		"published agreement is immutable")

	update := requestWithBody(t, router, http.MethodPut, "/api/agreements/agr-1",
		`{"content_md": "x"}`,
		map[string]string{"Content-Type": "application/json", "X-CSRF-Token": csrf.Value},
		session, csrf)
	assertEqual(t, "status passthrough", update.Code, http.StatusConflict)
	assertEqual(t, "normalized message",
		errorObject(t, update)["message"], "published agreement is immutable")

	last := st.audits[len(st.audits)-1]
	assertEqual(t, "audit action", last.Action, "update")
	assertEqual(t, "audit result", last.Result, "error")
}

func TestPublishMissingEnglishIsPassedThrough(t *testing.T) {
	// 上游 400 AGREEMENT_EN_REQUIRED(英文正文缺失,发布硬约束)原样透传,
	// BFF 不拦截不改编 —— 前端按 code 引导运营补齐英文内容
	router, st, _, session, csrf := newAgreementsTestServer(t, http.StatusBadRequest,
		`{"error": {"code": "AGREEMENT_EN_REQUIRED", "message": "发布要求已填写英文版正文"}}`)

	publish := postJSON(t, router, "/api/agreements/agr-1/publish",
		`{"reason": "提审"}`, session, csrf)
	assertEqual(t, "EN-required passthrough", publish.Code, http.StatusBadRequest)
	errObj := errorObject(t, publish)
	assertEqual(t, "EN-required code", errObj["code"], "AGREEMENT_EN_REQUIRED")

	last := st.audits[len(st.audits)-1]
	assertEqual(t, "audit action", last.Action, "publish")
	assertEqual(t, "audit result", last.Result, "error")
}
