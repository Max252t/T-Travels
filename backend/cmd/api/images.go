package main

import (
	"errors"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/Max252t/T-Travels/backend/internal/media"
	"github.com/gin-gonic/gin"
)

type imageSlots chan struct{}

func (slots imageSlots) acquire(c *gin.Context) bool {
	select {
	case slots <- struct{}{}:
		return true
	default:
		c.Header("Retry-After", "1")
		writeAPIError(c, http.StatusTooManyRequests, "IMAGE_BUSY", "Повторите запрос изображения позже")
		return false
	}
}

func readImageForm(c *gin.Context, imageField string, textFields ...string) (*media.Image, map[string]string, bool) {
	mediaType, params, err := mime.ParseMediaType(c.GetHeader("Content-Type"))
	encodings := c.Request.Header.Values("Content-Encoding")
	if err != nil || mediaType != "multipart/form-data" || params["boundary"] == "" || len(params["boundary"]) > 70 ||
		len(encodings) > 1 || (len(encodings) == 1 && !strings.EqualFold(encodings[0], "identity")) {
		writeAPIError(c, http.StatusUnsupportedMediaType, "UNSUPPORTED_MEDIA_TYPE", "Ожидается multipart/form-data без сжатия")
		return nil, nil, false
	}
	const maxBody = media.MaxImageSize + (16 << 10)
	if c.Request.ContentLength > maxBody {
		writeImageFormError(c, &http.MaxBytesError{Limit: maxBody})
		return nil, nil, false
	}
	reader := multipart.NewReader(http.MaxBytesReader(c.Writer, c.Request.Body, maxBody), params["boundary"])
	values := make(map[string]string, len(textFields))
	var photo *media.Image
	for {
		part, err := reader.NextRawPart()
		if err == io.EOF {
			return photo, values, true
		}
		if err != nil {
			writeImageFormError(c, err)
			return nil, nil, false
		}
		name := part.FormName()
		_, duplicate := values[name]
		if part.Header.Get("Content-Transfer-Encoding") != "" ||
			(name == imageField && (photo != nil || part.FileName() == "")) ||
			(name != imageField && (duplicate || part.FileName() != "" || !slices.Contains(textFields, name))) {
			writeImageFormError(c, nil)
			return nil, nil, false
		}
		limit := 1024
		if name == imageField {
			limit = media.MaxImageSize
		}
		data, err := io.ReadAll(io.LimitReader(part, int64(limit)+1))
		if len(data) > limit {
			writeImageFormError(c, &http.MaxBytesError{Limit: int64(limit)})
			return nil, nil, false
		}
		if err != nil {
			writeImageFormError(c, err)
			return nil, nil, false
		}
		if name != imageField {
			if !utf8.Valid(data) {
				writeImageFormError(c, nil)
				return nil, nil, false
			}
			values[name] = string(data)
			continue
		}
		contentType, err := media.ContentType(data, media.MaxImagePixels)
		if err != nil {
			writeAPIError(c, http.StatusUnsupportedMediaType, "UNSUPPORTED_IMAGE_MEDIA", "Нужен корректный JPEG или PNG до 4096 пикселей на сторону и 4 мегапикселей")
			return nil, nil, false
		}
		photo = &media.Image{ContentType: contentType, Data: data}
	}
}

func readImageUpload(c *gin.Context) (*media.Image, bool) {
	photo, _, ok := readImageForm(c, "file")
	if ok && photo == nil {
		writeImageFormError(c, nil)
		return nil, false
	}
	return photo, ok
}

func writeImageFormError(c *gin.Context, err error) {
	var tooLarge *http.MaxBytesError
	if errors.As(err, &tooLarge) {
		writeAPIError(c, http.StatusRequestEntityTooLarge, "REQUEST_TOO_LARGE", "Размер изображения или тела запроса превышает лимит")
		return
	}
	writeAPIError(c, http.StatusBadRequest, "INVALID_REQUEST", "Проверьте поля multipart/form-data")
}

func writeImage(c *gin.Context, photo media.Image) {
	if err := http.NewResponseController(c.Writer).SetWriteDeadline(time.Now().Add(10 * time.Second)); err != nil && !errors.Is(err, http.ErrNotSupported) {
		writeAPIError(c, http.StatusInternalServerError, "INTERNAL_ERROR", "Не удалось отправить изображение")
		return
	}
	c.Header("Cache-Control", "no-store")
	c.Header("X-Content-Type-Options", "nosniff")
	c.Data(http.StatusOK, photo.ContentType, photo.Data)
}
