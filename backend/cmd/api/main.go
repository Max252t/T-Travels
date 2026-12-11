package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"time"

	"github.com/Max252t/T-Travels/backend/api"
	"github.com/Max252t/T-Travels/backend/internal/auth"
	"github.com/Max252t/T-Travels/backend/internal/receipts"
	"github.com/Max252t/T-Travels/backend/internal/trips"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
)

func main() {
	if err := run(); err != nil {
		slog.Error("HTTP server stopped", "error", err)
		os.Exit(1)
	}
}

func run() error {
	origins, err := parseCORSOrigins(os.Getenv("CORS_ALLOWED_ORIGINS"))
	if err != nil {
		return err
	}
	jwtKey := []byte(os.Getenv("JWT_SECRET"))
	if len(jwtKey) < 32 {
		return errors.New("JWT_SECRET must be at least 32 bytes")
	}
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		return errors.New("DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, databaseURL)
	if err != nil {
		return errors.New("invalid PostgreSQL configuration")
	}
	defer pool.Close()
	if err := pool.Ping(ctx); err != nil {
		return errors.New("could not connect to PostgreSQL")
	}
	store, closeStore, err := newReceiptStore(ctx)
	if err != nil {
		return err
	}
	if closeStore != nil {
		defer closeStore()
	}
	tripService := trips.NewService(pool, store)
	cleanupCtx, stopCleanup := context.WithCancel(context.Background())
	cleanupDone := make(chan struct{})
	go func() {
		defer close(cleanupDone)
		tripService.RunReceiptCleanup(cleanupCtx)
	}()
	defer func() {
		stopCleanup()
		<-cleanupDone
	}()

	addr := os.Getenv("HTTP_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8080"
	}

	server := &http.Server{
		Addr:              addr,
		Handler:           withAPICORS(newRouter(auth.NewService(pool, jwtKey), tripService), origins),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      35 * time.Second,
	}
	slog.Info("starting HTTP server", "addr", addr)
	return server.ListenAndServe()
}

func newReceiptStore(ctx context.Context) (trips.ReceiptStore, func() error, error) {
	endpoint := os.Getenv("RECEIPTS_S3_ENDPOINT")
	directory := os.Getenv("RECEIPTS_LOCAL_DIR")
	if directory == "" && endpoint == "" && os.Getenv("AMVERA") == "1" {
		directory = "/data/receipts"
	}
	if directory != "" {
		store, err := receipts.NewLocal(directory)
		if err != nil {
			return nil, nil, fmt.Errorf("could not initialize local receipt storage: %w", err)
		}
		return store, store.Close, nil
	}
	bucket := os.Getenv("RECEIPTS_S3_BUCKET")
	if bucket == "" {
		bucket = "t-travels-receipts"
	}
	region := os.Getenv("RECEIPTS_S3_REGION")
	if region == "" {
		region = "us-east-1"
	}
	store, err := receipts.New(endpoint, os.Getenv("RECEIPTS_S3_ACCESS_KEY"), os.Getenv("RECEIPTS_S3_SECRET_KEY"), bucket, region)
	if err != nil {
		return nil, nil, err
	}
	if err := store.CheckBucket(ctx, os.Getenv("RECEIPTS_S3_CREATE_BUCKET") == "1"); err != nil {
		return nil, nil, err
	}
	return store, nil, nil
}

func newRouter(authService *auth.Service, tripService *trips.Service) *gin.Engine {
	router := gin.New()
	router.Use(gin.Recovery())
	router.GET("/healthz", func(c *gin.Context) {
		c.JSON(http.StatusOK, gin.H{"status": "ok"})
	})
	router.GET("/openapi.yaml", func(c *gin.Context) {
		c.Data(http.StatusOK, "application/yaml", []byte(api.Swagger))
	})
	authRoutes := router.Group("/api/v1/auth")
	authRoutes.POST("/register", registerUser(authService, make(imageSlots, 2)))
	authRoutes.POST("/login", loginUser(authService))
	authRoutes.POST("/refresh", refreshSession(authService))
	authRoutes.POST("/logout", logoutSession(authService))
	users := router.Group("/api/v1/users", requireAccessToken(authService))
	slots := make(imageSlots, 4)
	registerProfileRoutes(users, authService, slots)
	registerTripRoutes(router.Group("/api/v1", requireAccessToken(authService)), tripService, slots)
	return router
}
