module github.com/kawasima/souther-todomvc/go

go 1.27

require (
	github.com/kawasima/souther-todomvc/go/internal/todomvc v0.0.0
	github.com/raoh-project/raoh-go v0.9.0
	modernc.org/sqlite v1.60.1
)

require (
	github.com/dustin/go-humanize v1.0.1 // indirect
	github.com/google/uuid v1.6.0 // indirect
	github.com/mattn/go-isatty v0.0.24 // indirect
	github.com/ncruces/go-strftime v1.0.0 // indirect
	github.com/raoh-project/notation-199x/go v0.2.0 // indirect
	github.com/remyoudompheng/bigfft v0.0.0-20230129092748-24d4a6f8daec // indirect
	github.com/souther-lang/souther-native-compiler/bindings/go/runtime v0.1.0 // indirect
	golang.org/x/sys v0.48.0 // indirect
	modernc.org/libc v1.77.1 // indirect
	modernc.org/mathutil v1.7.1 // indirect
	modernc.org/memory v1.12.1 // indirect
)

// The binding bin/build.sh writes from ../model/todomvc.sou.
replace github.com/kawasima/souther-todomvc/go/internal/todomvc => ./build/binding
