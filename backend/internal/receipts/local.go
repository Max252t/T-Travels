package receipts

import (
	"context"
	"crypto/rand"
	"errors"
	"os"
	"runtime"
	"strings"
)

type LocalStore struct {
	root *os.Root
}

func NewLocal(directory string) (*LocalStore, error) {
	if err := os.MkdirAll(directory, 0700); err != nil {
		return nil, err
	}
	root, err := os.OpenRoot(directory)
	if err != nil {
		return nil, err
	}
	probe := ".probe-" + rand.Text()
	file, err := root.OpenFile(probe, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err == nil {
		err = errors.Join(file.Close(), root.Remove(probe))
	}
	if err != nil {
		root.Close()
		return nil, err
	}
	return &LocalStore{root: root}, nil
}

func (s *LocalStore) Close() error {
	return s.root.Close()
}

func (s *LocalStore) Put(ctx context.Context, key, _ string, data []byte) error {
	name, err := localReceiptName(ctx, key)
	if err != nil {
		return err
	}
	file, err := s.root.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	_, writeErr := file.Write(data)
	if writeErr != nil {
		return errors.Join(writeErr, file.Close())
	}
	if err := errors.Join(file.Sync(), file.Close()); err != nil {
		return err
	}
	if err := s.syncDirectory(); err != nil {
		return err
	}
	return ctx.Err()
}

func (s *LocalStore) Get(ctx context.Context, key string, size int64) ([]byte, error) {
	name, err := localReceiptName(ctx, key)
	if err != nil {
		return nil, err
	}
	file, err := s.root.Open(name)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	data, err := readReceiptObject(file, size)
	if err != nil {
		return nil, err
	}
	return data, ctx.Err()
}

func (s *LocalStore) Delete(ctx context.Context, key string) error {
	name, err := localReceiptName(ctx, key)
	if err != nil {
		return err
	}
	if err := s.root.Remove(name); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	return s.syncDirectory()
}

func (s *LocalStore) syncDirectory() error {
	if runtime.GOOS == "windows" {
		return nil
	}
	directory, err := s.root.Open(".")
	if err != nil {
		return err
	}
	return errors.Join(directory.Sync(), directory.Close())
}

func localReceiptName(ctx context.Context, key string) (string, error) {
	if err := ctx.Err(); err != nil {
		return "", err
	}
	name, ok := strings.CutPrefix(key, "receipts/")
	if !ok || name == "" || strings.ContainsFunc(name, func(c rune) bool {
		return (c < 'A' || c > 'Z') && (c < '2' || c > '7')
	}) {
		return "", errors.New("invalid receipt object key")
	}
	return name, nil
}
