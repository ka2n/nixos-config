// vim:set ft=javascript

const path = require('path');
const os = require('os');
const cp = require('child_process');
const fs = require('fs');

const main = () => {
  const config = loadConfig();
  const argv = process.argv.slice(2);
  for (const url of argv) {
    open(config, url);
  }
}

function open(config, url) {
  let cmd = config.browser;
  const rule = config.rules.find(r => r.pattern.test(url));
  if (!rule) {
    spawnDetached(cmd, [url]);
    return
  };

  url = rule.modify(url);
  if (rule.select_container) {
    url = selectContainer(config, url);
    if (url === null) return;
  }
  cmd = rule.cmd ?? config.browser
  spawnDetached(cmd, [url]);
}

function selectContainer(config, url) {
  const profile = path.join(os.homedir(), '.zen', 'default');
  const { identities } = JSON.parse(fs.readFileSync(path.join(profile, 'containers.json'), 'utf8'));
  const builtins = { 1: 'Personal', 2: 'Work', 3: 'Banking', 4: 'Shopping' };
  const containers = identities.filter(c => c.public);
  const labels = containers.map(c =>
    `${(c.name || builtins[c.userContextId] || 'Container').replace(/[\r\n\t]/g, ' ')} [${c.userContextId}]`
  );
  const result = cp.spawnSync(config.container_menu, [
    '-dmenu', '-i', '-no-custom', '-format', 'i', '-p', 'Open in container',
  ], { input: ['通常どおり開く', ...labels].join('\n') + '\n', encoding: 'utf8' });
  if (result.error) throw result.error;
  if (result.status === 1) return null;
  if (result.status !== 0) throw new Error('Container selection failed');
  const selected = result.stdout.trim();
  if (!/^\d+$/.test(selected)) return null;
  if (Number(selected) === 0) return url;
  const container = containers[Number(selected) - 1];
  if (!container) return null;
  const params = new URLSearchParams({
    id: `firefox-container-${container.userContextId}`,
    url,
  });
  return `ext+container:${params.toString()}`;
}

function spawnDetached(cmd, args) {
  cp.spawn(cmd, args, { detached: true, stdio: 'ignore' });
}

function loadConfig() {
  const configDir = path.resolve(
    process.env.XDG_CONFIG_HOME || path.join(os.homedir(), ".config"),
    "x-open-url"
  );

  // 一般的な設定を読み込み (必須)
  const generalConfigPath = path.join(configDir, "config.json");
  const generalConfig = require(generalConfigPath);

  // 個人的な設定を読み込み
  const privateConfigPath = path.join(configDir, "config.private.json");
  const privateConfig = fs.existsSync(privateConfigPath)
    ? require(privateConfigPath)
    : {};

  // マージ（private が優先）
  const merged = {
    browser: privateConfig.browser ?? generalConfig.browser,
    container_menu: privateConfig.container_menu ?? generalConfig.container_menu,
    rules: [
      ...(generalConfig.rules || []),
      ...(privateConfig.rules || [])
    ]
  };

  const rules = merged.rules.map(rule => {
    return {
      ...rule,
      pattern: new RegExp(rule.pattern),
      modify: transformModifyConfig(rule.mods),
    }
  });

  return {
    rules,
    browser: merged.browser,
    container_menu: merged.container_menu,
  };
}

function transformModifyConfig(modifications) {
  return (input) => {
    if (!(modifications && modifications.length > 0)) return input;
    return modifications.reduce((v, { action, data }) => {
      switch (action) {
        case "url_replace": {
          return v.replace(new RegExp(data[0]), data[1]);
        }
        case "prepend": {
          return data + v;
        }
        case "append": {
          return v + data;
        }
        case "uri_encode": {
          return encodeURIComponent(v);
        }
      }
      return v
    }, input);
  }
}

main()
