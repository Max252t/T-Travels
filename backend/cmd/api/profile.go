package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/Max252t/T-Travels/backend/internal/auth"
	"github.com/Max252t/T-Travels/backend/internal/idempotency"
	"github.com/gin-gonic/gin"
)

const userIDContextKey = "user_id"

type profileRoutes struct {
	service *auth.Service
	slots   imageSlots
}

func registerProfileRoutes(users *gin.RouterGroup, service *auth.Service, slots imageSlots) {
	h := profileRoutes{service: service, slots: slots}
	users.GET("/me", getCurrentUser(service))
	users.PATCH("/me", h.update)
	users.PUT("/me/avatar", h.putAvatar)
	users.DELETE("/me/avatar", h.deleteAvatar)
	users.GET("/:userId/avatar", h.avatar)
}

func requireAccessToken(service *auth.Service) gin.HandlerFunc {
	return func(c *gin.Context) {
		headers := c.Request.Header.Values("Authorization")
		if len(headers) != 1 {
			unauthorized(c)
			return
		}
		scheme, raw, ok := strings.Cut(headers[0], " ")
		if !ok || !strings.EqualFold(scheme, "Bearer") {
			unauthorized(c)
			return
		}
		id, err := service.AccessSubject(strings.TrimSpace(raw))
		if err != nil {
			unauthorized(c)
			return
		}
		c.Set(userIDContextKey, id)
		c.Next()
	}
}

func getCurrentUser(service *auth.Service) gin.HandlerFunc {
	return func(c *gin.Context) {
		ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second)
		defer cancel()
		user, err := service.UserByID(ctx, c.GetString(userIDContextKey))
		switch {
		case err == nil:
			c.Header("Cache-Control", "no-store")
			c.JSON(http.StatusOK, user)
		case errors.Is(err, auth.ErrAccessToken):
			unauthorized(c)
		default:
			slog.Error("could not read current user", "error_type", fmt.Sprintf("%T", err))
			writeAPIError(c, http.StatusInternalServerError, "INTERNAL_ERROR", "Не удалось получить профиль")
		}
	}
}

func (h profileRoutes) update(c *gin.Context) {
	key, ok := idempotencyKey(c)
	if !ok {
		return
	}
	request := decodeJSONRequest[struct {
		Name nonNull[string] `json:"name"`
	}](c)
	if request == nil {
		return
	}
	if request.Name.value == nil {
		writeAPIError(c, http.StatusBadRequest, "INVALID_REQUEST", "Укажите имя")
		return
	}
	h.apply(c, key, "update-profile", auth.ProfilePatch{Name: request.Name.value}, http.StatusOK)
}

func (h profileRoutes) putAvatar(c *gin.Context) {
	key, ok := idempotencyKey(c)
	if !ok || !h.slots.acquire(c) {
		return
	}
	defer func() { <-h.slots }()
	photo, ok := readImageUpload(c)
	if ok {
		h.apply(c, key, "put-avatar", auth.ProfilePatch{Avatar: photo}, http.StatusNoContent)
	}
}

func (h profileRoutes) deleteAvatar(c *gin.Context) {
	key, ok := idempotencyKey(c)
	if ok && noBody(c) {
		h.apply(c, key, "delete-avatar", auth.ProfilePatch{RemoveAvatar: true}, http.StatusNoContent)
	}
}

func (h profileRoutes) apply(c *gin.Context, key, operation string, patch auth.ProfilePatch, status int) {
	ctx, cancel := tripContext(c)
	defer cancel()
	user, err := h.service.UpdateProfile(ctx, c.GetString(userIDContextKey), key, operation, patch)
	var invalid *auth.ValidationError
	switch {
	case errors.As(err, &invalid):
		writeAPIError(c, http.StatusBadRequest, "INVALID_REQUEST", invalid.Message)
	case errors.Is(err, auth.ErrAccessToken):
		unauthorized(c)
	case errors.Is(err, idempotency.ErrKeyReused):
		writeTripResult(c, 0, nil, err)
	case err != nil:
		slog.Error("could not update profile", "error_type", fmt.Sprintf("%T", err))
		writeAPIError(c, http.StatusInternalServerError, "INTERNAL_ERROR", "Не удалось изменить профиль")
	case status == http.StatusNoContent:
		c.Status(status)
	default:
		c.Header("Cache-Control", "no-store")
		c.JSON(status, user)
	}
}

func (h profileRoutes) avatar(c *gin.Context) {
	userID, ok := resourceID(c, "userId")
	if !ok || !h.slots.acquire(c) {
		return
	}
	defer func() { <-h.slots }()
	ctx, cancel := tripContext(c)
	defer cancel()
	photo, err := h.service.Avatar(ctx, c.GetString(userIDContextKey), userID)
	if errors.Is(err, auth.ErrAvatarNotFound) {
		writeAPIError(c, http.StatusNotFound, "AVATAR_NOT_FOUND", "Аватар не найден")
		return
	}
	if err != nil {
		slog.Error("could not read avatar", "error_type", fmt.Sprintf("%T", err))
		writeAPIError(c, http.StatusInternalServerError, "INTERNAL_ERROR", "Не удалось получить аватар")
		return
	}
	writeImage(c, photo)
}

func unauthorized(c *gin.Context) {
	c.Header("WWW-Authenticate", "Bearer")
	c.Abort()
	writeAPIError(c, http.StatusUnauthorized, "INVALID_ACCESS_TOKEN", "Требуется действующий access-токен")
}
