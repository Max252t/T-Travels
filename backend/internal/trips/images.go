package trips

import (
	"context"
	"errors"

	"github.com/Max252t/T-Travels/backend/internal/idempotency"
	"github.com/Max252t/T-Travels/backend/internal/media"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

var ErrImageNotFound = errors.New("trip image not found")

func (s *Service) Image(ctx context.Context, userID, tripID string) (media.Image, error) {
	var photo media.Image
	err := s.pool.QueryRow(ctx, `SELECT i.content_type, i.data FROM trip_images i
		JOIN trip_members m ON m.trip_id = i.trip_id
		WHERE i.trip_id = $1::text::uuid AND m.user_id = $2::text::uuid AND m.left_at IS NULL`,
		tripID, userID).Scan(&photo.ContentType, &photo.Data)
	if errors.Is(err, pgx.ErrNoRows) {
		return media.Image{}, ErrImageNotFound
	}
	return photo, err
}

func (s *Service) UpdateImage(ctx context.Context, userID, tripID, key string, photo *media.Image) error {
	operation := "put-trip-image/"
	if photo == nil {
		operation = "delete-trip-image/"
	}
	_, err := inTransaction(ctx, s.pool, func(tx pgx.Tx) (bool, error) {
		if err := requireOwner(ctx, tx, userID, tripID); err != nil {
			return false, err
		}
		return idempotency.Do(ctx, tx, userID, key, operation+tripID, photo.Fingerprint(), func() (bool, error) {
			if err := lockTrip(ctx, tx, tripID); err != nil {
				return false, err
			}
			var result pgconn.CommandTag
			var err error
			if photo == nil {
				result, err = tx.Exec(ctx, `DELETE FROM trip_images WHERE trip_id = $1::text::uuid`, tripID)
			} else {
				result, err = tx.Exec(ctx, `INSERT INTO trip_images (trip_id, content_type, data)
					VALUES ($1::text::uuid, $2, $3)
					ON CONFLICT (trip_id) DO UPDATE SET content_type = EXCLUDED.content_type, data = EXCLUDED.data
					WHERE (trip_images.content_type, trip_images.data) IS DISTINCT FROM (EXCLUDED.content_type, EXCLUDED.data)`,
					tripID, photo.ContentType, photo.Data)
			}
			if err != nil {
				return false, err
			}
			if result.RowsAffected() != 0 {
				if err := bumpSnapshotRevision(ctx, tx, tripID); err != nil {
					return false, err
				}
			}
			return true, nil
		})
	})
	return err
}
