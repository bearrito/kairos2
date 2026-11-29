// robot-info: a stand-alone diagnostic tool shipped as a Kairos sysext.
//
// Reports which OS image and boot slot are running and which system
// extensions are currently merged. Statically linked, no dependencies on the
// base image, read-only: it only reads /etc, /proc and /run.
package main

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// Set at build time: -ldflags "-X main.version=v0.1.0"
var version = "dev"

func readKV(path string) map[string]string {
	kv := map[string]string{}
	f, err := os.Open(path)
	if err != nil {
		return kv
	}
	defer f.Close()
	s := bufio.NewScanner(f)
	for s.Scan() {
		k, v, ok := strings.Cut(s.Text(), "=")
		if ok {
			kv[k] = strings.Trim(v, `"`)
		}
	}
	return kv
}

func bootSlot() string {
	b, err := os.ReadFile("/proc/cmdline")
	if err != nil {
		return "unknown"
	}
	cmd := string(b)
	switch {
	case strings.Contains(cmd, "recovery"):
		return "recovery"
	case strings.Contains(cmd, "passive"):
		return "passive"
	case strings.Contains(cmd, "active"):
		return "active"
	}
	return "unknown (see /proc/cmdline)"
}

func merged(dir string) []string {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	var names []string
	for _, e := range entries {
		names = append(names, e.Name())
	}
	sort.Strings(names)
	return names
}

func main() {
	if len(os.Args) > 1 && (os.Args[1] == "--version" || os.Args[1] == "-v") {
		fmt.Println(version)
		return
	}

	host, _ := os.Hostname()
	rel := readKV("/etc/kairos-release")

	fmt.Printf("robot-info %s\n\n", version)
	fmt.Printf("%-14s %s\n", "hostname", host)
	fmt.Printf("%-14s %s\n", "os image", rel["KAIROS_RELEASE"])
	fmt.Printf("%-14s %s %s\n", "flavor", rel["KAIROS_FLAVOR"], rel["KAIROS_FLAVOR_RELEASE"])
	fmt.Printf("%-14s %s\n", "trusted boot", rel["KAIROS_TRUSTED_BOOT"])
	fmt.Printf("%-14s %s\n", "boot slot", bootSlot())

	fmt.Println("\nmerged system extensions (/run/extensions):")
	exts := merged("/run/extensions")
	if len(exts) == 0 {
		fmt.Println("  (none)")
	}
	for _, e := range exts {
		target, _ := filepath.EvalSymlinks(filepath.Join("/run/extensions", e))
		fmt.Printf("  %-40s -> %s\n", e, target)
	}
}
