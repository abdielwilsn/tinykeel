package web

import (
	"net/http"

	"tinykeel/internal/store"
)

// Roadmap placeholders.
//
// The sidebar lists sections that are on the roadmap but not built yet, each
// with a "Soon" badge, so the shape of the product is visible from day one.
// Clicking one lands on a generic "coming soon" page that says what the section
// will do. When a real feature ships, its route here is replaced by the real
// handler and the "Soon" badge comes off the nav link — nothing else moves.

// comingSoonData drives the placeholder page (templates/coming_soon.html).
type comingSoonData struct {
	Icon    string   // hero glyph key understood by coming_soon.html
	Heading string   // page + tab title
	Lead    string   // one- or two-sentence description
	Points  []string // bullet list of what the section will include
	Crumb   string   // breadcrumb label on project-scoped placeholders
}

// comingSoonGlobal renders an account-level placeholder with the named sidebar
// section highlighted.
func (s *Server) comingSoonGlobal(nav string, d comingSoonData) handler {
	return func(w http.ResponseWriter, r *http.Request, sess store.Session) {
		s.render(w, r, "coming_soon", http.StatusOK, pageFor(sess, d.Heading, nav, d))
	}
}

// comingSoonSite renders a project-scoped placeholder: the sidebar shows the
// project's own sections with the named one active.
func (s *Server) comingSoonSite(nav string, d comingSoonData) handler {
	return func(w http.ResponseWriter, r *http.Request, sess store.Session) {
		site, ok := s.siteFromPath(w, r)
		if !ok {
			return
		}
		s.render(w, r, "coming_soon", http.StatusOK, sitePageFor(sess, site, nav, d.Crumb, d))
	}
}

// registerComingSoon mounts every roadmap placeholder route. Keep these grouped
// so it is obvious what is scaffolding versus a shipped feature.
func (s *Server) registerComingSoon(m *http.ServeMux) {
	// ---- account level ----
	m.HandleFunc("GET /deployments", s.auth(s.comingSoonGlobal("deployments", comingSoonData{
		Icon:    "layers",
		Heading: "Deployments",
		Lead:    "Every deployment across all your projects in one timeline — who shipped what, when, and how long it took.",
		Points: []string{
			"A single feed of deploys from every project and environment",
			"Filter by project, branch, author or status",
			"Redeploy or roll back straight from the list",
			"Commit, author and build duration on every row",
		},
	})))
	m.HandleFunc("GET /analytics", s.auth(s.comingSoonGlobal("analytics", comingSoonData{
		Icon:    "chart",
		Heading: "Analytics",
		Lead:    "Traffic and performance across your projects, without adding a third-party script.",
		Points: []string{
			"Requests, bandwidth and response times over time",
			"Top pages, referrers and countries",
			"Status-code and error-rate breakdown",
			"Privacy-friendly: no cookies, no personal data",
		},
	})))
	m.HandleFunc("GET /usage", s.auth(s.comingSoonGlobal("usage", comingSoonData{
		Icon:    "gauge",
		Heading: "Usage",
		Lead:    "What you're running and how close you are to your limits, at a glance.",
		Points: []string{
			"CPU, memory and disk per server",
			"Bandwidth and database size over the month",
			"Usage measured against your plan's limits",
			"Export the raw numbers as CSV",
		},
	})))
	m.HandleFunc("GET /domains", s.auth(s.comingSoonGlobal("domains", comingSoonData{
		Icon:    "globe",
		Heading: "Domains",
		Lead:    "Every domain you manage, in one place — not buried inside individual projects.",
		Points: []string{
			"All domains and subdomains across your projects",
			"TLS status and certificate expiry at a glance",
			"DNS records, where TinyKeel manages the zone",
			"Attach a domain to a project in one step",
		},
	})))
	m.HandleFunc("GET /vulnerabilities", s.auth(s.comingSoonGlobal("vulnerabilities", comingSoonData{
		Icon:    "bug",
		Heading: "Vulnerabilities",
		Lead:    "Known security issues in your dependencies and runtimes, across every project.",
		Points: []string{
			"Scan lockfiles for dependency CVEs",
			"Severity and the version that fixes each one",
			"Runtime and OS-package advisories for your servers",
			"An alert when a new CVE affects something you run",
		},
	})))
	m.HandleFunc("GET /support", s.auth(s.comingSoonGlobal("support", comingSoonData{
		Icon:    "chat",
		Heading: "Support",
		Lead:    "Help when you need it — docs, status and a way to reach a human.",
		Points: []string{
			"Open a ticket and track its replies",
			"Live service status and incident history",
			"Searchable docs and step-by-step guides",
			"Community discussion for how-to questions",
		},
	})))

	// ---- project level ----
	m.HandleFunc("GET /sites/{id}/analytics", s.auth(s.comingSoonSite("analytics", comingSoonData{
		Icon:    "chart",
		Heading: "Analytics",
		Crumb:   "Analytics",
		Lead:    "Traffic and performance for this project, per environment.",
		Points: []string{
			"Visits and requests over time",
			"Top pages and referrers",
			"Status codes and error rate",
			"Production and preview environments side by side",
		},
	})))
	m.HandleFunc("GET /sites/{id}/databases", s.auth(s.comingSoonSite("databases", comingSoonData{
		Icon:    "db",
		Heading: "Databases",
		Crumb:   "Databases",
		Lead:    "The databases this project uses, managed from inside the project.",
		Points: []string{
			"See every database attached to this project",
			"Size, connections and recent growth",
			"Create or attach a database without leaving the project",
			"Jump straight into the table browser",
		},
	})))
	m.HandleFunc("GET /sites/{id}/cdn", s.auth(s.comingSoonSite("cdn", comingSoonData{
		Icon:    "cloud",
		Heading: "CDN & caching",
		Crumb:   "CDN",
		Lead:    "Serve this project's static assets from the edge and control how they're cached.",
		Points: []string{
			"Cache static assets close to your visitors",
			"Purge the cache automatically on every deploy",
			"Per-path cache-control and TTL rules",
			"Cache hit-rate and bandwidth saved",
		},
	})))
	m.HandleFunc("GET /sites/{id}/firewall", s.auth(s.comingSoonSite("firewall", comingSoonData{
		Icon:    "lock",
		Heading: "Firewall",
		Crumb:   "Firewall",
		Lead:    "Rules that decide who reaches this project before a request hits your app.",
		Points: []string{
			"Allow or block by IP address or country",
			"Rate-limit abusive clients",
			"Bot and known-bad-actor filtering",
			"Custom rules on paths, methods and headers",
		},
	})))
	m.HandleFunc("GET /sites/{id}/vulnerabilities", s.auth(s.comingSoonSite("vulnerabilities", comingSoonData{
		Icon:    "bug",
		Heading: "Vulnerabilities",
		Crumb:   "Vulnerabilities",
		Lead:    "Security issues found in this project's dependencies and runtime.",
		Points: []string{
			"Dependency CVEs from your lockfile",
			"Severity and the fix version for each",
			"Runtime and OS-package advisories",
			"Checked again on every deploy",
		},
	})))
}
