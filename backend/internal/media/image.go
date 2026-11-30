package media

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"image"
	_ "image/jpeg"
	_ "image/png"
)

const (
	MaxImageSize   = 2 << 20
	MaxImagePixels = 4_000_000
)

var ErrInvalidImage = errors.New("invalid image format or dimensions")

type Image struct {
	ContentType string
	Data        []byte
}

func (i *Image) Fingerprint() [sha256.Size]byte {
	if i == nil {
		return [sha256.Size]byte{}
	}
	return sha256.Sum256(i.Data)
}

func ContentType(data []byte, maxPixels int64) (string, error) {
	config, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || (format != "jpeg" && format != "png") || config.Width < 1 || config.Height < 1 ||
		config.Width > 4096 || config.Height > 4096 || int64(config.Width)*int64(config.Height) > maxPixels {
		return "", ErrInvalidImage
	}
	if _, _, err := image.Decode(bytes.NewReader(data)); err != nil {
		return "", err
	}
	return "image/" + format, nil
}

func AvatarURL(userID string) string {
	return "/api/v1/users/" + userID + "/avatar"
}
