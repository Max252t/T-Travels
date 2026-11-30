package main

import (
	"net/http"

	"github.com/gin-gonic/gin"
)

func (h tripRoutes) getImage(c *gin.Context) {
	tripID, ok := resourceID(c, "tripId")
	if !ok || !h.imageSlots.acquire(c) {
		return
	}
	defer func() { <-h.imageSlots }()
	ctx, cancel := tripContext(c)
	defer cancel()
	photo, err := h.service.Image(ctx, c.GetString(userIDContextKey), tripID)
	if err != nil {
		writeTripResult(c, 0, nil, err)
		return
	}
	writeImage(c, photo)
}

func (h tripRoutes) putImage(c *gin.Context) {
	tripID, ok := resourceID(c, "tripId")
	if !ok {
		return
	}
	key, ok := idempotencyKey(c)
	if !ok || !h.imageSlots.acquire(c) {
		return
	}
	defer func() { <-h.imageSlots }()
	photo, ok := readImageUpload(c)
	if !ok {
		return
	}
	ctx, cancel := tripContext(c)
	defer cancel()
	err := h.service.UpdateImage(ctx, c.GetString(userIDContextKey), tripID, key, photo)
	writeTripResult(c, http.StatusNoContent, nil, err)
}

func (h tripRoutes) deleteImage(c *gin.Context) {
	tripID, ok := resourceID(c, "tripId")
	if !ok {
		return
	}
	key, ok := idempotencyKey(c)
	if !ok || !noBody(c) {
		return
	}
	ctx, cancel := tripContext(c)
	defer cancel()
	err := h.service.UpdateImage(ctx, c.GetString(userIDContextKey), tripID, key, nil)
	writeTripResult(c, http.StatusNoContent, nil, err)
}
