import Foundation

/// Built-in vocabulary for people who talk tech: product names, languages, tools and acronyms, spelled the way
/// they're written. Applied after recognition, before the person's own dictionary.
///
/// Three kinds of fix, from safest to most specific:
/// - `terms`: the right spelling and capitals ("github" → "GitHub"). Terms that are also everyday words
///   (`everyday`: slack, react, rest, bash…) are never recased on their own, only in `phrases` that make them clear.
/// - `phrases`: how the recognizer splits or mishears names ("next js" → "Next.js", "hugging face" → "Hugging Face").
/// - `contextual`: common words that are names only next to a telltale word ("get status" → "git status").
public enum TechVocabulary {
    public static let terms: [String] = [
        // Companies, products and services
        "GitHub", "GitLab", "Bitbucket", "Figma", "FigJam", "Vercel", "Netlify", "Supabase", "Firebase", "Heroku",
        "Cloudflare", "DigitalOcean", "Kubernetes", "Docker", "Terraform", "Ansible", "Jenkins", "CircleCI", "Datadog",
        "Grafana", "Prometheus", "Sentry", "PagerDuty", "Postman", "Jira", "Confluence", "Trello", "Asana", "Airtable",
        "Zapier", "HubSpot", "Salesforce", "Shopify", "WordPress", "Webflow", "Framer", "Canva", "Miro", "Loom",
        "Calendly", "Zoom", "Discord", "Telegram", "WhatsApp", "LinkedIn", "YouTube", "TikTok", "Instagram", "Reddit",
        "Substack", "Medium", "Gmail", "Dropbox", "OneDrive", "SharePoint", "Twilio", "SendGrid", "Mailchimp",
        "Intercom", "Mixpanel", "Amplitude", "Segment", "PostHog", "Snowflake", "Databricks", "BigQuery", "Redshift",
        "MongoDB", "PostgreSQL", "Postgres", "MySQL", "SQLite", "Redis", "Elasticsearch", "Kafka", "RabbitMQ",
        "Cassandra", "DynamoDB", "Neo4j", "Pinecone", "Weaviate", "Algolia", "Auth0", "Okta", "Clerk", "Stripe",
        "PayPal", "Plaid", "Brex", "Ramp", "Retool", "Bubble", "Replit", "CodeSandbox", "StackBlitz", "Copilot",
        "OpenAI", "ChatGPT", "Anthropic", "Claude", "Gemini", "Mistral", "Llama", "Perplexity", "Midjourney",
        "Cohere", "Groq", "Ollama", "LangChain", "LlamaIndex", "Wisp", "ElevenLabs", "Apify", "Seedance",
        // Apple platform
        "macOS", "iOS", "iPadOS", "watchOS", "visionOS", "tvOS", "Xcode", "SwiftUI", "UIKit", "AppKit", "TestFlight",
        "CocoaPods", "iCloud", "iPhone", "iPad", "MacBook", "AirPods",
        // Languages, frameworks and runtimes
        "JavaScript", "TypeScript", "Python", "Kotlin", "Golang", "Haskell", "Elixir", "Scala", "Clojure", "Erlang",
        "Node.js", "Next.js", "Nuxt", "Vue.js", "Svelte", "SvelteKit", "Angular", "Remix", "Astro", "Deno", "Bun",
        "Vite", "Webpack", "Babel", "ESLint", "Prettier", "Tailwind", "Bootstrap", "jQuery", "Redux", "Zustand",
        "GraphQL", "gRPC", "Django", "Flask", "FastAPI", "Laravel", "Rails", "Spring", "Express", "NestJS",
        "PyTorch", "TensorFlow", "NumPy", "Pandas", "Jupyter", "scikit-learn", "Keras", "CUDA", "WebAssembly",
        "Flutter", "Dart", "Electron", "Tauri", "Unity", "Unreal",
        // Developer tools and workflow
        "VS Code", "Neovim", "Vim", "Emacs", "IntelliJ", "PyCharm", "WebStorm", "Homebrew", "npm", "pnpm", "Yarn",
        "pip", "Cargo", "Gradle", "Maven", "Git", "Bash", "Zsh", "PowerShell", "Linux", "Ubuntu", "Debian",
        "Windows", "Android", "Chromium", "WebKit", "Safari", "Firefox", "Arc",
        // Cloud
        "AWS", "GCP", "Azure", "EC2", "S3", "Lambda", "CloudFront", "Route 53", "EKS", "GKE",
        // Acronyms
        "API", "APIs", "SDK", "SDKs", "CLI", "GUI", "UI", "UX", "CI/CD", "LLM", "LLMs", "RAG", "MCP",
        "GPU", "GPUs", "CPU", "TPU", "RAM", "SSD", "SaaS", "PaaS", "IaaS", "B2B", "B2C", "MVP", "KPI", "KPIs", "OKR",
        "OKRs", "ROI", "ARR", "MRR", "CAC", "LTV", "GTM", "SEO", "CRM", "ERP", "QA", "PR", "PRs", "PM", "CTO", "CEO",
        "CFO", "COO", "VP", "HTTP", "HTTPS", "URL", "URLs", "DNS", "SSL", "TLS", "SSH", "VPN", "CDN", "JSON", "YAML",
        "XML", "CSV", "HTML", "CSS", "SQL", "NoSQL", "REST", "OAuth", "JWT", "SSO", "SAML", "2FA", "iOS", "AI", "ML",
        "NLP", "AGI", "OCR", "ETL", "DevOps", "MLOps", "SRE", "IDE", "OSS", "PDF", "SLA", "SOC 2", "GDPR", "HIPAA",
        "WWDC", "YC",
    ]

    /// Terms whose lowercase form is an everyday English word. (macOS's spell checker can't tell: it accepts
    /// "kubernetes" and "api" as words, so this list is explicit.)
    public static let everyday: Set<String> = [
        "medium", "segment", "snowflake", "ramp", "bubble", "spring", "express", "rails", "remix", "astro", "bun", "arc",
        "unity", "unreal", "lambda", "cargo", "yarn", "dart", "flutter", "electron", "babel", "prettier", "bootstrap",
        "pandas", "zoom", "loom", "clerk", "plaid", "stripe", "intercom", "amplitude", "sentry", "postman", "framer",
        "mistral", "llama", "perplexity", "cohere", "gemini", "copilot", "windows", "safari", "angular", "bash", "git",
        "pip", "vim", "azure", "chromium", "jenkins", "prometheus", "confluence", "discord", "telegram", "redshift",
        "pinecone", "retool", "miro", "rest", "ram", "rag", "coo", "spark", "swift", "rust", "go", "slack", "linear",
        "notion", "react", "cursor", "wisp", "elixir", "scala", "keras", "maven", "android", "debian", "okta", "groq",
        "cassandra", "redis", "postgres", "vue", "deno", "vite", "svelte", "nuxt", "flask", "django", "laravel",
    ]

    /// Spoken or misheard forms → written form. Matched as whole words, case-insensitively.
    public static let phrases: [(String, String)] = [
        ("next js", "Next.js"), ("next dot js", "Next.js"), ("node js", "Node.js"), ("node dot js", "Node.js"),
        ("vue js", "Vue.js"), ("nest js", "NestJS"), ("vs code", "VS Code"), ("visual studio code", "VS Code"),
        ("hugging face", "Hugging Face"), ("chat gpt", "ChatGPT"), ("chat g p t", "ChatGPT"), ("open ai", "OpenAI"),
        ("git hub", "GitHub"), ("git lab", "GitLab"), ("type script", "TypeScript"), ("java script", "JavaScript"),
        ("post gres", "Postgres"), ("postgre sql", "PostgreSQL"), ("my sql", "MySQL"), ("mongo db", "MongoDB"),
        ("dynamo db", "DynamoDB"), ("big query", "BigQuery"), ("fast api", "FastAPI"), ("graph ql", "GraphQL"),
        ("mac os", "macOS"), ("i os", "iOS"), ("x code", "Xcode"), ("swift ui", "SwiftUI"), ("dev ops", "DevOps"),
        ("ci cd", "CI/CD"), ("ci slash cd", "CI/CD"), ("o auth", "OAuth"), ("web assembly", "WebAssembly"),
        ("lang chain", "LangChain"), ("llama index", "LlamaIndex"), ("pie torch", "PyTorch"), ("pi torch", "PyTorch"),
        ("tensor flow", "TensorFlow"), ("num pie", "NumPy"), ("num py", "NumPy"), ("j query", "jQuery"),
        ("es lint", "ESLint"), ("home brew", "Homebrew"), ("kuber nets", "Kubernetes"), ("cuber netes", "Kubernetes"),
        ("k8s", "Kubernetes"), ("figma file", "Figma file"), ("in figma", "in Figma"), ("on github", "on GitHub"),
        ("slack channel", "Slack channel"), ("slack message", "Slack message"), ("on slack", "on Slack"),
        ("in slack", "in Slack"), ("in notion", "in Notion"), ("notion doc", "Notion doc"), ("notion page", "Notion page"),
        ("in linear", "in Linear"), ("linear ticket", "Linear ticket"), ("linear issue", "Linear issue"),
        ("in cursor", "in Cursor"), ("react native", "React Native"), ("react app", "React app"),
        ("react component", "React component"), ("in react", "in React"), ("swift code", "Swift code"),
        ("in swift", "in Swift"), ("rust code", "Rust code"), ("in rust", "in Rust"), ("go code", "Go code"),
        ("stripe checkout", "Stripe checkout"), ("in stripe", "in Stripe"), ("claude code", "Claude Code"),
        ("y combinator", "Y Combinator"), ("super base", "Supabase"), ("superbase", "Supabase"), ("versel", "Vercel"),
        ("versal", "Vercel"), ("versell", "Vercel"), ("versale", "Vercel"), ("warcell", "Vercel"), ("worcel", "Vercel"),
        ("worcell", "Vercel"), ("hiroku", "Heroku"), ("eleven labs", "ElevenLabs"), ("11 labs", "ElevenLabs"),
        ("11labs", "ElevenLabs"), ("seed dance", "Seedance"), ("series a", "Series A"),
        ("series b", "Series B"), ("app store", "App Store"), ("play store", "Play Store"),
    ]

    /// The recognizer hears "git" as "get"; next to a git subcommand it can only mean git.
    public static let gitCommands = ["status", "commit", "push", "pull", "checkout", "clone", "rebase", "merge",
                                     "stash", "diff", "log", "branch", "fetch", "add", "reset", "init", "blame", "cherry-pick"]

    /// Applies the built-in vocabulary.
    public static func apply(_ text: String) -> String {
        var output = text
        // "get status" → "git status", and "get hub" → "GitHub".
        output = replace(output, pattern: "\\b[Gg]et (?=(?:" + gitCommands.joined(separator: "|") + ")\\b)", with: "git ")
        for (spoken, written) in phrases {
            output = replace(output, pattern: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: spoken).replacingOccurrences(of: " ", with: "[ -]") + "(?![\\p{L}\\p{N}])",
                             with: NSRegularExpression.escapedTemplate(for: written), caseInsensitive: true)
        }
        for term in terms where !term.contains(" ") {
            let lower = term.lowercased()
            // Recase only names that aren't everyday words ("figma" yes; "slack", "react" no).
            guard lower != term, !everyday.contains(lower) else { continue }
            output = replace(output, pattern: "(?<![\\p{L}\\p{N}._/-])" + NSRegularExpression.escapedPattern(for: term) + "(?![\\p{L}\\p{N}_/-]|\\.[\\p{L}])",
                             with: NSRegularExpression.escapedTemplate(for: term), caseInsensitive: true)
        }
        return output
    }

    private static func replace(_ text: String, pattern: String, with template: String, caseInsensitive: Bool = false) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}
