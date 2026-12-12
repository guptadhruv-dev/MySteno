import Foundation

nonisolated enum VocabularyPack: String, Codable, CaseIterable, Identifiable, Sendable {
    case developer

    var id: Self { self }

    var displayName: String {
        switch self {
        case .developer: "Software development"
        }
    }

    var detail: String {
        switch self {
        case .developer: "Tools, languages, and services such as Kubernetes, PostgreSQL, and OAuth."
        }
    }

    var terms: [VocabularyPlan.Term] {
        switch self {
        case .developer: Self.developerTerms
        }
    }

    private static let developerTerms: [VocabularyPlan.Term] = [
        "kubectl", "Kubernetes", "Nginx", "GitHub", "GitLab", "Bitbucket", "Jenkins", "CircleCI",
        "Redis", "PostgreSQL", "Postgres", "MySQL", "SQLite", "MongoDB", "DynamoDB", "ClickHouse",
        "Elasticsearch", "Kafka", "RabbitMQ", "BigQuery", "Snowflake", "Databricks",
        "OAuth", "JWT", "gRPC", "GraphQL", "YAML", "TOML", "JSON", "WebSocket", "WebAssembly",
        "TypeScript", "JavaScript", "Node.js", "npm", "pnpm", "Vite", "Webpack", "esbuild",
        "Next.js", "Nuxt", "SvelteKit", "Tailwind", "Redux", "Zustand", "Deno",
        "Vercel", "Netlify", "Heroku", "Supabase", "Firebase", "Cloudflare", "Prisma",
        "PyTorch", "TensorFlow", "NumPy", "scikit-learn", "Jupyter", "FastAPI", "Pydantic", "Django",
        "Celery", "Grafana", "Prometheus", "PagerDuty", "Sentry", "Datadog",
        "Terraform", "Ansible", "Helm", "Dockerfile", "EC2", "IAM",
        "macOS", "iOS", "iPadOS", "watchOS", "visionOS", "SwiftUI", "UIKit", "AppKit", "Xcode",
        "CocoaPods", "Homebrew", "Ubuntu", "Kotlin", "Golang",
        "Neovim", "tmux", "zshrc", "stdout", "stderr", "localhost", "regex", "monorepo", "Turborepo",
        "DevOps", "SSH", "CUDA", "Core ML", "Hugging Face", "Ollama", "LangChain", "OpenAI", "Anthropic",
        "Jira", "Confluence", "Figma", "ESLint", "Prettier",
    ].map { VocabularyPlan.Term(text: $0, aliases: developerAliases[$0] ?? []) }

    private static let developerAliases: [String: [String]] = [
        "kubectl": ["kube control", "kube cuddle", "kube cuttle", "kube C T L"],
        "Nginx": ["engine x"],
        "Postgres": ["post gres", "postgress"],
        "PostgreSQL": ["postgres Q L", "post gres sequel"],
        "MySQL": ["my sequel"],
        "SQLite": ["sequel lite", "sequel light", "SQ lite"],
        "stdout": ["standard out", "std out"],
        "stderr": ["standard error", "std err"],
        "scikit-learn": ["sci kit learn", "scikit learn"],
        "NumPy": ["num pie", "numb pie"],
        "PyTorch": ["pie torch"],
        "Core ML": ["CoreML"],
        "Next.js": ["next JS", "nextjs"],
        "Node.js": ["node JS", "nodejs"],
        "WebSocket": ["web socket"],
        "WebAssembly": ["web assembly"],
        "GraphQL": ["graph QL"],
        "OAuth": ["O auth"],
        "Hugging Face": ["hugging face"],
    ]
}
