#!/usr/bin/env node

const { execSync } = require('child_process');
const path = 'G:\\work\\team-collaboration-workspace';

console.log('🚀 Team Collaboration Workspace Setup');

// 1. Install npm dependencies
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

// 3. Install skills
console.log('\n[3] Installing skills...');
execSync('npx skills add flutter/agent-plugins@flutter-apply-architecture-best-practices -g -y', { cwd: path, stdio: 'inherit' });
execSync('npx skills add vercel-labs/agent-skills@web-design-guidelines -g -y', { cwd: path, stdio: 'inherit' });
execSync('npx skills add nextlevelbuilder/ui-ux-pro-max-skill@design -g -y', { cwd: path, stdio: 'inherit' });

console.log('\n✅ Workspace setup complete!');
console.log('   Skills are loaded from: C:\\Users\\flutter\\.agents\\skills\\');
console.log('   Use npx skills find to discover more.');
