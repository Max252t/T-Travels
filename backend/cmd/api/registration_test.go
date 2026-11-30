package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"image"
	"image/png"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/Max252t/T-Travels/backend/internal/auth"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/argon2"
)

const registerPath = "/api/v1/auth/register"

func TestRegistrationRejectsInvalidBodies(t *testing.T) {
	router := newRouter(auth.NewService(nil, nil), nil)
	contract := loadContract(t, router)
	for _, test := range []struct {
		name        string
		contentType string
		body        string
		status      int
	}{
		{"duplicate", "application/json", `{"email":"first@example.test","email":"second@example.test","name":"Анна","password":"correct horse battery staple"}`, 400},
		{"unknown", "application/json", `{"email":"first@example.test","name":"Анна","password":"correct horse battery staple","role":"owner"}`, 400},
		{"trailing", "application/json", `{"email":"first@example.test","name":"Анна","password":"correct horse battery staple"} {}`, 400},
		{"short password", "application/json", `{"email":"first@example.test","name":"Анна","password":"1234567"}`, 400},
		{"unsupported media", "text/plain", `{}`, 415},
		{"too large", "application/json", strings.Repeat(" ", 4097), 413},
	} {
		t.Run(test.name, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodPost, registerPath, strings.NewReader(test.body))
			request.Header.Set("Content-Type", test.contentType)
			response := httptest.NewRecorder()
			router.ServeHTTP(response, request)
			if response.Code != test.status {
				t.Fatalf("got status %d, want %d", response.Code, test.status)
			}
			validateResponse(t, contract, request, response)
		})
	}
}

func TestRegisterPostgres(t *testing.T) {
	databaseURL := os.Getenv("TEST_DATABASE_URL")
	if databaseURL == "" {
		t.Skip("TEST_DATABASE_URL is unset")
	}
	pool, err := pgxpool.New(t.Context(), databaseURL)
	if err != nil {
		t.Fatal("could not configure test PostgreSQL connection")
	}
	t.Cleanup(pool.Close)
	email := "Register-" + rand.Text() + "@example.test"
	normalizedEmail := strings.ToLower(email)
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if _, err := pool.Exec(ctx, "DELETE FROM users WHERE email = $1", normalizedEmail); err != nil {
			t.Error("could not remove test registration")
		}
	})

	router := newRouter(auth.NewService(pool, nil), nil)
	contract := loadContract(t, router)
	const password = "браслет1"
	var avatar bytes.Buffer
	if err := png.Encode(&avatar, image.NewRGBA(image.Rect(0, 0, 2, 2))); err != nil {
		t.Fatal(err)
	}
	for _, attempt := range []struct {
		email  string
		status int
	}{
		{email, http.StatusCreated},
		{normalizedEmail, http.StatusConflict},
	} {
		body, contentType := imageFormBody(t, "avatar", avatar.Bytes(), map[string]string{
			"email": attempt.email, "password": password, "name": "  Анна  ",
		})
		request := httptest.NewRequest(http.MethodPost, registerPath, body)
		request.Header.Set("Content-Type", contentType)
		response := httptest.NewRecorder()
		router.ServeHTTP(response, request)
		if response.Code != attempt.status {
			t.Fatalf("got status %d, want %d", response.Code, attempt.status)
		}
		validateResponse(t, contract, request, response)
		if attempt.status == http.StatusCreated {
			var user auth.User
			if err := json.Unmarshal(response.Body.Bytes(), &user); err != nil {
				t.Fatal(err)
			}
			if user.ID == "" || user.Email != normalizedEmail || user.Name != "Анна" || user.AvatarURL != "/api/v1/users/"+user.ID+"/avatar" {
				t.Fatal("unexpected registered user")
			}
			var data []byte
			err := pool.QueryRow(t.Context(), `SELECT data FROM user_avatars WHERE user_id = $1::text::uuid`, user.ID).Scan(&data)
			if err != nil || !bytes.Equal(data, avatar.Bytes()) {
				t.Fatal("registration did not persist the avatar", err)
			}
		}
	}

	var hash string
	err = pool.QueryRow(t.Context(), "SELECT password_hash FROM users WHERE email = $1", normalizedEmail).Scan(&hash)
	if err != nil {
		t.Fatal("could not read registered user from PostgreSQL")
	}
	fields := strings.Split(hash, "$")
	if len(fields) != 6 || fields[1] != "argon2id" || fields[2] != "v=19" || fields[3] != "m=19456,t=2,p=1" {
		t.Fatal("unexpected password hash format")
	}
	salt, err := base64.RawStdEncoding.DecodeString(fields[4])
	if err != nil || len(salt) != 16 {
		t.Fatal("invalid password hash salt")
	}
	key := argon2.IDKey([]byte(password), salt, 2, 19456, 1, 32)
	if base64.RawStdEncoding.EncodeToString(key) != fields[5] {
		t.Fatal("stored password hash does not match the submitted password")
	}
}

func imageFormBody(t *testing.T, fileField string, data []byte, fields map[string]string) (*bytes.Buffer, string) {
	t.Helper()
	body := new(bytes.Buffer)
	form := multipart.NewWriter(body)
	for name, value := range fields {
		if err := form.WriteField(name, value); err != nil {
			t.Fatal(err)
		}
	}
	part, err := form.CreateFormFile(fileField, "photo.png")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := part.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := form.Close(); err != nil {
		t.Fatal(err)
	}
	return body, form.FormDataContentType()
}
