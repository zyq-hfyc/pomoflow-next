// agreement_handlers.go —— App 协议配置与发布接口(P5 商店合规前置,2027-01-02)。
//
// 与 release_handlers.go 同一职责边界:参数校验、RBAC(路由链)、审计与上游
// 代理;版本/正文数据全部来自 sync-server /internal/agreements*。与 releases
// 的关键差异由上游裁决:BFF 不提供 unpublish;published/retired 不可改不可删
// (上游 409 AGREEMENT_IMMUTABLE),纠错 = 创建新版本并发布。
package httpapi

import (
	"encoding/json"
	"net/http"
	"net/url"
	"strings"

	"github.com/gin-gonic/gin"
)

// 审计模块名,与前端筛选项保持一致。
const moduleAgreements = "agreements"

// internalAgreementPath 拼上游协议路径,id 走 PathEscape 防路径拼接注入。
func internalAgreementPath(agreementID, suffix string) string {
	return "/internal/agreements/" + url.PathEscape(agreementID) + suffix
}

// handleListAgreements 全状态版本列表,透传上游。
func (s *Server) handleListAgreements(c *gin.Context) {
	var raw json.RawMessage
	if err := s.upstream.Do(c.Request.Context(), http.MethodGet, "/internal/agreements",
		nil, nil, &raw); err != nil {
		s.proxyUpstreamError(c, err)
		return
	}
	c.Data(http.StatusOK, "application/json; charset=utf-8", raw)
}

type createAgreementRequest struct {
	AgreementType string `json:"agreement_type"`
	Title         string `json:"title"`
	ContentMd     string `json:"content_md"`
	TitleEn       string `json:"title_en"`
	ContentMdEn   string `json:"content_md_en"`
	Reason        string `json:"reason"`
}

func (s *Server) handleCreateAgreement(c *gin.Context) {
	identity := currentIdentity(c)

	var req createAgreementRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		writeError(c, http.StatusBadRequest, "INVALID_BODY",
			"body must be JSON with agreement_type and content_md")
		return
	}
	req.AgreementType = strings.TrimSpace(req.AgreementType)
	req.ContentMd = strings.TrimSpace(req.ContentMd)
	if req.AgreementType == "" {
		writeError(c, http.StatusBadRequest, "AGREEMENT_TYPE_REQUIRED", "agreement_type is required")
		return
	}
	if req.ContentMd == "" {
		writeError(c, http.StatusBadRequest, "CONTENT_REQUIRED", "content_md is required")
		return
	}

	var raw json.RawMessage
	err := s.upstream.Do(c.Request.Context(), http.MethodPost, "/internal/agreements",
		nil, gin.H{"agreement_type": req.AgreementType, "title": req.Title,
			"content_md": req.ContentMd, "title_en": req.TitleEn,
			"content_md_en": req.ContentMdEn}, &raw)
	if err != nil {
		if auditErr := s.recordAudit(c, &identity, moduleAgreements, "create", "agreement",
			req.AgreementType, "error", req.Reason, gin.H{"upstream_code": upstreamErrCode(err)}); auditErr != nil {
			internalError(c, auditErr)
			return
		}
		s.proxyUpstreamError(c, err)
		return
	}
	if err := s.recordAudit(c, &identity, moduleAgreements, "create", "agreement",
		req.AgreementType, "ok", req.Reason, nil); err != nil {
		internalError(c, err)
		return
	}
	c.Data(http.StatusCreated, "application/json; charset=utf-8", raw)
}

type updateAgreementRequest struct {
	Title       *string `json:"title"`
	ContentMd   *string `json:"content_md"`
	TitleEn     *string `json:"title_en"`
	ContentMdEn *string `json:"content_md_en"`
	Reason      string  `json:"reason"`
}

// handleUpdateAgreement 仅 draft 可改(上游裁决,409 AGREEMENT_IMMUTABLE);
// title/content_md(/_en)传了才更新(nil = 保留现值)。
// 发布硬约束在上游:英文正文为空时 publish 返回 400 AGREEMENT_EN_REQUIRED。
func (s *Server) handleUpdateAgreement(c *gin.Context) {
	agreementID := c.Param("id")
	identity := currentIdentity(c)

	var req updateAgreementRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		writeError(c, http.StatusBadRequest, "INVALID_BODY", "body must be JSON")
		return
	}
	body := gin.H{}
	if req.Title != nil {
		body["title"] = *req.Title
	}
	if req.ContentMd != nil {
		body["content_md"] = *req.ContentMd
	}
	if req.TitleEn != nil {
		body["title_en"] = *req.TitleEn
	}
	if req.ContentMdEn != nil {
		body["content_md_en"] = *req.ContentMdEn
	}
	if len(body) == 0 {
		writeError(c, http.StatusBadRequest, "NOTHING_TO_UPDATE", "title/content_md/title_en/content_md_en 至少传一项")
		return
	}

	var raw json.RawMessage
	err := s.upstream.Do(c.Request.Context(), http.MethodPut,
		internalAgreementPath(agreementID, ""), nil, body, &raw)
	if err != nil {
		if auditErr := s.recordAudit(c, &identity, moduleAgreements, "update", "agreement",
			agreementID, "error", req.Reason, gin.H{"upstream_code": upstreamErrCode(err)}); auditErr != nil {
			internalError(c, auditErr)
			return
		}
		s.proxyUpstreamError(c, err)
		return
	}
	if err := s.recordAudit(c, &identity, moduleAgreements, "update", "agreement",
		agreementID, "ok", req.Reason, nil); err != nil {
		internalError(c, err)
		return
	}
	c.Data(http.StatusOK, "application/json; charset=utf-8", raw)
}

// handlePublishAgreement 发布即生效(无 unpublish);同 type 旧 published 版本
// 由上游事务内转 retired。
func (s *Server) handlePublishAgreement(c *gin.Context) {
	agreementID := c.Param("id")
	identity := currentIdentity(c)

	var req struct {
		Reason string `json:"reason"`
	}
	// body 可为空对象;格式错误仍拒绝,避免审计 reason 链路不可信
	if err := c.ShouldBindJSON(&req); err != nil {
		writeError(c, http.StatusBadRequest, "INVALID_BODY", "body must be JSON object")
		return
	}

	var raw json.RawMessage
	err := s.upstream.Do(c.Request.Context(), http.MethodPost,
		internalAgreementPath(agreementID, "/publish"), nil, gin.H{}, &raw)
	if err != nil {
		if auditErr := s.recordAudit(c, &identity, moduleAgreements, "publish", "agreement",
			agreementID, "error", req.Reason, gin.H{"upstream_code": upstreamErrCode(err)}); auditErr != nil {
			internalError(c, auditErr)
			return
		}
		s.proxyUpstreamError(c, err)
		return
	}
	if err := s.recordAudit(c, &identity, moduleAgreements, "publish", "agreement",
		agreementID, "ok", req.Reason, nil); err != nil {
		internalError(c, err)
		return
	}
	c.Data(http.StatusOK, "application/json; charset=utf-8", raw)
}

// handleDeleteAgreement 仅 draft 可删;published/retired 由上游 409 拒绝
// (retired 行是同意留痕的回溯依据,必须保留)。
func (s *Server) handleDeleteAgreement(c *gin.Context) {
	agreementID := c.Param("id")
	identity := currentIdentity(c)

	var req struct {
		Reason string `json:"reason"`
	}
	_ = c.ShouldBindJSON(&req) // DELETE 允许空 body;有 body 则取 reason

	var raw json.RawMessage
	err := s.upstream.Do(c.Request.Context(), http.MethodDelete,
		internalAgreementPath(agreementID, ""), nil, nil, &raw)
	if err != nil {
		if auditErr := s.recordAudit(c, &identity, moduleAgreements, "delete", "agreement",
			agreementID, "error", req.Reason, gin.H{"upstream_code": upstreamErrCode(err)}); auditErr != nil {
			internalError(c, auditErr)
			return
		}
		s.proxyUpstreamError(c, err)
		return
	}
	if err := s.recordAudit(c, &identity, moduleAgreements, "delete", "agreement",
		agreementID, "ok", req.Reason, nil); err != nil {
		internalError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
