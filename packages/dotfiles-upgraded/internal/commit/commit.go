// Package commit validates the commit names the daemon receives from GitHub
// and from announcements before they reach a flake ref or an API path.
package commit

// Target is a commit to switch to and what CI said about it.
type Target struct {
	Sha string
	// NarHash names the commit's source tree, or is empty when only GitHub
	// named the commit.
	NarHash string
	// Derivations maps a flake output name, such as chicago, to the .drv of its
	// system, for the outputs whose .drv CI uploaded to the cache.
	Derivations map[string]string
}

// IsObjectID reports whether s is a full SHA-1 or SHA-256 hex object name.
func IsObjectID(s string) bool {
	if len(s) != 40 && len(s) != 64 {
		return false
	}
	for _, r := range s {
		if (r < '0' || r > '9') && (r < 'a' || r > 'f') {
			return false
		}
	}
	return true
}
