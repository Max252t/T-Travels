package receipts

import (
	"bytes"
	"crypto/rand"
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestLocalStorePersistsReceipts(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "receipts")
	key := "receipts/" + rand.Text()
	data := []byte("receipt contents")
	size := int64(len(data))

	store, err := NewLocal(dir)
	if err != nil {
		t.Fatal(err)
	}
	writeErr := store.Put(t.Context(), key, "image/png", data)
	if err := errors.Join(writeErr, store.Close()); err != nil {
		t.Fatal(err)
	}

	store, err = NewLocal(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if err := store.Put(t.Context(), key, "image/png", []byte("other receipt")); !errors.Is(err, os.ErrExist) {
		t.Fatalf("existing receipt overwritten: %v", err)
	}
	got, err := store.Get(t.Context(), key, size)
	if err != nil || !bytes.Equal(got, data) {
		t.Fatalf("could not read saved receipt: %q, %v", got, err)
	}
	if _, err := store.Get(t.Context(), key, size-1); err == nil {
		t.Fatal("receipt with unexpected size was accepted")
	}
	for range 2 {
		if err := store.Delete(t.Context(), key); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := store.Get(t.Context(), key, size); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("deleted receipt still available: %v", err)
	}
}

func TestLocalStoreRejectsInvalidKeys(t *testing.T) {
	store, err := NewLocal(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	for _, key := range []string{"receipts/../FILE", `receipts/..\FILE`, "receipts/dir/FILE", "receipts/", "/FILE"} {
		if err := store.Put(t.Context(), key, "image/png", []byte{1}); err == nil {
			t.Errorf("accepted invalid receipt key %q", key)
		}
	}
}
