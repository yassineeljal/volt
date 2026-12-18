package main

import (
	"bytes"
	"os"
	"testing"
)

func TestCommittedVectorsAreUpToDate(t *testing.T) {
	want, err := generate()
	if err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(outputPath)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, want) {
		t.Fatal("test-vectors.json is stale: run `make vectors`")
	}
}
