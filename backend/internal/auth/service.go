package auth

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"net/mail"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/Max252t/T-Travels/backend/internal/media"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/argon2"
	"golang.org/x/time/rate"
)

const (
	argonMemoryKiB = 19 * 1024
	argonTime      = 2
	argonThreads   = 1
	argonKeyBytes  = 32
	argonSaltBytes = 16
)

var (
	ErrEmailTaken = errors.New("email already registered")
	ErrBusy       = errors.New("authentication capacity reached")
)

type ValidationError struct {
	Message string
}

func (e *ValidationError) Error() string {
	return e.Message
}

type User struct {
	ID        string `json:"id"`
	Email     string `json:"email"`
	Name      string `json:"name"`
	AvatarURL string `json:"avatar_url,omitempty"`
}

type Service struct {
	pool      *pgxpool.Pool
	hashSlots chan struct{}
	jwtKey    []byte
	logins    *rate.Limiter
}

func NewService(pool *pgxpool.Pool, jwtKey []byte) *Service {
	return &Service{pool: pool, hashSlots: make(chan struct{}, 4), jwtKey: jwtKey,
		logins: rate.NewLimiter(rate.Every(200*time.Millisecond), 10)}
}

func (s *Service) Register(ctx context.Context, email, password, name string) (User, error) {
	return s.RegisterWithAvatar(ctx, email, password, name, nil)
}

func (s *Service) RegisterWithAvatar(ctx context.Context, email, password, name string, avatar *media.Image) (User, error) {
	if !validEmail(email) {
		return User{}, &ValidationError{Message: "Укажите корректный email"}
	}
	trimmedName, err := normalizeName(name)
	if err != nil {
		return User{}, err
	}
	if !validPassword(password) {
		return User{}, &ValidationError{Message: "Пароль должен содержать от 8 до 128 символов"}
	}

	if err := s.acquireHashSlot(ctx); err != nil {
		return User{}, err
	}
	defer func() { <-s.hashSlots }()
	hash := hashPassword(password)
	var contentType *string
	var data []byte
	if avatar != nil {
		contentType, data = &avatar.ContentType, avatar.Data
	}
	user, err := scanUser(s.pool.QueryRow(ctx, `
		WITH registered AS (
			INSERT INTO users (email, password_hash, name)
			VALUES (lower($1), $2, $3)
			ON CONFLICT (lower(email)) DO NOTHING
			RETURNING id, email, name
		), avatar AS (
			INSERT INTO user_avatars (user_id, content_type, data)
			SELECT id, $4::text, $5::bytea FROM registered WHERE $4 IS NOT NULL
			RETURNING user_id
		)
		SELECT r.id::text, r.email, r.name, a.user_id IS NOT NULL
		FROM registered r LEFT JOIN avatar a ON a.user_id = r.id
	`, email, hash, trimmedName, contentType, data))
	if errors.Is(err, pgx.ErrNoRows) {
		return User{}, ErrEmailTaken
	}
	return user, err
}

func normalizeName(name string) (string, error) {
	trimmed := strings.TrimSpace(name)
	if trimmed == "" || utf8.RuneCountInString(name) > 100 || strings.ContainsRune(name, 0) {
		return "", &ValidationError{Message: "Имя должно содержать от 1 до 100 символов"}
	}
	return trimmed, nil
}

func validEmail(email string) bool {
	address, err := mail.ParseAddress(email)
	return err == nil && len(email) <= 254 && !strings.ContainsRune(email, 0) && address.Address == email
}

func validPassword(password string) bool {
	length := utf8.RuneCountInString(password)
	return length >= 8 && length <= 128
}

func (s *Service) acquireHashSlot(ctx context.Context) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	select {
	case s.hashSlots <- struct{}{}:
		return nil
	default:
		return ErrBusy
	}
}

var passwordHashPrefix = fmt.Sprintf("$argon2id$v=%d$m=%d,t=%d,p=%d$", argon2.Version, argonMemoryKiB, argonTime, argonThreads)

func hashPassword(password string) string {
	var salt [argonSaltBytes]byte
	rand.Read(salt[:])
	key := argon2.IDKey([]byte(password), salt[:], argonTime, argonMemoryKiB, argonThreads, argonKeyBytes)
	return passwordHashPrefix + base64.RawStdEncoding.EncodeToString(salt[:]) + "$" + base64.RawStdEncoding.EncodeToString(key)
}
