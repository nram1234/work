# AGENTS.md

## Workspace Setup

This is a comprehensive workspace for Flutter and web development with all skills installed and ready to use. Skills are loaded automatically from ~/.agents/skills/ directory.

### Key Skills

#### Flutter Development
- **flutter/agent-plugins/flutter-apply-architecture-best-practices** - Architecture best practices for Flutter apps
- **flutter/agent-plugins/flutter-build-responsive-layout** - Responsive layout guidelines
- **flutter/agent-plugins/flutter-fix-layout-issues** - Fixes layout overflow and unbounded constraints
- **flutter/agent-plugins/flutter-add-widget-test** - Widget testing patterns
- **flutter/agent-plugins/flutter-add-integration-test** - Integration testing setup
- **flutter/agent-plugins/flutter-implement-json-serialization** - JSON serialization implementation
- **flutter/agent-plugins/flutter-setup-declarative-routing** - Declarative routing setup
- **flutter/agent-plugins/flutter-setup-localization** - Localization setup
- **flutter/agent-plugins/flutter-add-widget-preview** - Widget preview functionality
- **flutter/agent-plugins/flutter-use-http-package** - HTTP package usage

#### Web Development
- **vercel-labs/agent-skills@web-design-guidelines** - Web design guidelines
- **anthropics/skills@frontend-design** - Frontend design principles
- **vercel-labs/agent-skills@deploy-to-vercel** - Vercel deployment guidelines
- **vercel-labs/agent-skills@vercel-optimize** - Performance optimization
- **addyosmani/agent-skills@performance-optimization** - Performance optimization
- **addyosmani/web-quality-skills@accessibility** - Accessibility guidelines
- **addyosmani/web-quality-skills@performance** - Performance optimization
- **uizze.sh@ui-taste** - UI taste guidelines

#### Design (Manual, Non-AI)
- **vercel-labs/agent-skills@web-design-guidelines** - Web design guidelines
- **leonxlnx/taste-skill@design-taste-frontend** - Frontend design taste
- **addyosmani/agent-skills@api-and-interface-design** - API and interface design
- **wshobson/agents@tailwind-design-system** - Tailwind design system
- **nicohodt/claude-code-ui-ux-skill@ui-ux-pro-max** - UI/UX design system

#### Architecture & Project Setup
- **nrwl/nx-ai-agents-config@nx-workspace** - NX workspace configuration
- **mattpocock/skills@loop-me** - Project loop management
- **giuseppe-trisciuoglio/developer-kit@turborepo-monorepo** - Monorepo setup
- **nextlevelbuilder/ui-ux-pro-max-skill@design** - Design system guidelines

### Getting Started

1. Clone this workspace to your project directory
2. Skills will automatically load from ~/.agents/skills/
3. Use `npx skills find` to discover additional skills
4. Use `npx skills add <package>` to install new skills (if needed)

### Collaboration

This workspace is designed for team collaboration. Share the workspace setup with your team members, and they can use the same skills automatically.

### Recommended Tools

- Use `flutter` for mobile app development
- Use `nextjs` or `react` for web development
- Use `design-system` and `ui-ux-pro-max` skills for design consistency
- Use `performance-optimization` and `accessibility` skills for quality assurance

## Skill Installation

To install additional skills, use:
npx skills add <owner/repo@skill> -g -y

Example:
npx skills add vercel-labs/agent-skills@web-design-guidelines -g -y