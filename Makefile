.PHONY: test test-go test-swift test-ui vectors project app lint run

test: test-go test-swift

test-go:
	cd server && go vet ./... && go test -race ./...
	cd tools/vectors && go vet ./... && go test ./...

test-swift:
	cd apple/VoltKit && swift test

SIMULATOR ?= iPhone 17

test-ui: project
	cd apple && xcodebuild -project Volt.xcodeproj -scheme Volt \
		-destination 'platform=iOS Simulator,name=$(SIMULATOR)' test

vectors:
	cd tools/vectors && go run .

project:
	cd apple && xcodegen generate

app: project
	cd apple && xcodebuild -project Volt.xcodeproj -scheme Volt \
		-destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

lint:
	cd server && golangci-lint run ./...
	cd tools/vectors && golangci-lint run --config ../../server/.golangci.yml ./...
	swiftlint --strict
	swift format lint --strict --recursive apple/VoltKit/Sources apple/VoltKit/Tests apple/VoltKit/Package.swift apple/Volt apple/VoltAutoFill apple/VoltUITests
	python3 tools/check-localizations.py

run:
	cd server && go run ./cmd/volt-server
