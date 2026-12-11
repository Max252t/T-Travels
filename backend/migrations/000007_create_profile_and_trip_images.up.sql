CREATE TABLE user_avatars (
    user_id UUID PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    content_type TEXT NOT NULL CHECK (content_type IN ('image/jpeg', 'image/png')),
    data BYTEA NOT NULL CHECK (octet_length(data) BETWEEN 1 AND 2097152)
);

CREATE TABLE trip_images (
    trip_id UUID PRIMARY KEY REFERENCES trips (id) ON DELETE CASCADE,
    content_type TEXT NOT NULL CHECK (content_type IN ('image/jpeg', 'image/png')),
    data BYTEA NOT NULL CHECK (octet_length(data) BETWEEN 1 AND 2097152)
);
