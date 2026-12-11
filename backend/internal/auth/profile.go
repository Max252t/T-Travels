package auth

import (
	"context"
	"crypto/sha256"
	"errors"

	"github.com/Max252t/T-Travels/backend/internal/idempotency"
	"github.com/Max252t/T-Travels/backend/internal/media"
	"github.com/jackc/pgx/v5"
)

var ErrAvatarNotFound = errors.New("avatar not found")

type ProfilePatch struct {
	Name         *string
	Avatar       *media.Image
	RemoveAvatar bool
}

func scanUser(row pgx.Row) (User, error) {
	var user User
	var hasAvatar bool
	err := row.Scan(&user.ID, &user.Email, &user.Name, &hasAvatar)
	if hasAvatar {
		user.AvatarURL = media.AvatarURL(user.ID)
	}
	return user, err
}

func (s *Service) Avatar(ctx context.Context, viewerID, userID string) (media.Image, error) {
	var avatar media.Image
	err := s.pool.QueryRow(ctx, `SELECT a.content_type, a.data FROM user_avatars a
		WHERE a.user_id = $1::text::uuid AND ($1::text = $2::text OR EXISTS (
			SELECT 1 FROM trip_members member JOIN trip_members viewer ON viewer.trip_id = member.trip_id
			WHERE member.user_id = a.user_id AND member.left_at IS NULL
				AND viewer.user_id = $2::text::uuid AND viewer.left_at IS NULL
		))`, userID, viewerID).Scan(&avatar.ContentType, &avatar.Data)
	if errors.Is(err, pgx.ErrNoRows) {
		return media.Image{}, ErrAvatarNotFound
	}
	return avatar, err
}

func (s *Service) UpdateProfile(ctx context.Context, userID, key, operation string, patch ProfilePatch) (User, error) {
	if patch.Name != nil {
		name, err := normalizeName(*patch.Name)
		if err != nil {
			return User{}, err
		}
		patch.Name = &name
	}
	fingerprint := struct {
		Name         *string
		Avatar       [sha256.Size]byte
		RemoveAvatar bool
	}{patch.Name, patch.Avatar.Fingerprint(), patch.RemoveAvatar}
	var user User
	err := pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		var exists bool
		err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM users WHERE id = $1::text::uuid)`, userID).Scan(&exists)
		if err != nil {
			return err
		}
		if !exists {
			return ErrAccessToken
		}
		user, err = idempotency.Do(ctx, tx, userID, key, operation, fingerprint, func() (User, error) {
			var currentName string
			if err := tx.QueryRow(ctx, `SELECT name FROM users WHERE id = $1::text::uuid FOR NO KEY UPDATE`, userID).Scan(&currentName); err != nil {
				return User{}, err
			}
			nameChanged := patch.Name != nil && *patch.Name != currentName
			avatarChanged, err := updateAvatar(ctx, tx, userID, patch)
			if err != nil {
				return User{}, err
			}
			if nameChanged || avatarChanged {
				if _, err := tx.Exec(ctx, `UPDATE users SET name = COALESCE($2::text, name), updated_at = now()
					WHERE id = $1::text::uuid`, userID, patch.Name); err != nil {
					return User{}, err
				}
				if _, err := tx.Exec(ctx, `WITH member_trips AS (
					SELECT t.id FROM trips t JOIN trip_members m ON m.trip_id = t.id
					WHERE m.user_id = $1::text::uuid AND ($2::boolean OR m.left_at IS NULL)
					ORDER BY t.id FOR UPDATE OF t
				)
				UPDATE trips SET snapshot_revision = snapshot_revision + 1
				FROM member_trips WHERE trips.id = member_trips.id`, userID, nameChanged); err != nil {
					return User{}, err
				}
			}
			return readUser(ctx, tx, userID)
		})
		return err
	})
	return user, err
}

func updateAvatar(ctx context.Context, tx pgx.Tx, userID string, patch ProfilePatch) (bool, error) {
	switch {
	case patch.Avatar != nil:
		result, err := tx.Exec(ctx, `INSERT INTO user_avatars (user_id, content_type, data)
			VALUES ($1::text::uuid, $2, $3)
			ON CONFLICT (user_id) DO UPDATE SET content_type = EXCLUDED.content_type, data = EXCLUDED.data
			WHERE (user_avatars.content_type, user_avatars.data) IS DISTINCT FROM (EXCLUDED.content_type, EXCLUDED.data)`,
			userID, patch.Avatar.ContentType, patch.Avatar.Data)
		return result.RowsAffected() != 0, err
	case patch.RemoveAvatar:
		result, err := tx.Exec(ctx, `DELETE FROM user_avatars WHERE user_id = $1::text::uuid`, userID)
		return result.RowsAffected() != 0, err
	default:
		return false, nil
	}
}
