#!/usr/bin/env node

const { execSync } = require('child_process');
const path = '/g:/work';

console.log('🚀 Flutter & Web Workspace Setup');

// 1. Install core dependencies
console.log('\n[1] Installing npm dependencies...');
execSync('npm install', { cwd: path, stdio: 'inherit' });

// 2. Verify flutter is installed
console.log('\n[2] Verifying Flutter installation...');
try {
  const result = execSync('flutter --version', { encoding: 'utf8', cwd: path });
  console.log(result.trim());
} catch (e) {
  console.error('Flutter not found. Please install Flutter first.');
  process.exit(1);
}

// 3. Run architecture best practices plugin
console.log('\n[3] Applying Flutter Architecture Best Practices...');
execSync('npx skills add flutter/agent-plugins@flutter-apply-architecture-best-practices -g -y', { cwd: path, stdio: 'inherit' });

// 4. Set up workspace configuration
console.log('\n[4] Setting up workspace config...');
execSync('npx skills add nrwl/nx-ai-agents-config@nx-workspace -g -y', { cwd: path, stdio: 'inherit' });

// 5. Update all skills
console.log('\n[5] Updating all skills...');
execSync('npx skills update -g -y', { cwd: path, stdio: 'inherit' });

console.log('\n✅ Workspace setup complete!');
console.log('   Skills are loaded from:', path + '/.agents/skills/');
console.log('   Use npx skills find to discover more.');
