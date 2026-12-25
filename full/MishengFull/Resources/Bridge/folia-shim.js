//
// folia-shim.js — MishengFull 原生桥 shim（document-start 注入）
//
// 在任何页面脚本之前定义 window.Capacitor / FoliaNative / FoliaMods / FoliaNode /
// FoliaMusicdlNative，把前端对 Capacitor 插件的调用桥到 Swift 侧 'folia' 消息通道。
// 浏览器 harness（无 window.webkit）时走 fetch 直连 fallback，便于本地验收。
//
// 平台判定取舍（依据 src/services/nativeAndroidBridge.ts:519、src/platform/runtime.ts:9、
// src/services/nativeLocalMusic.ts:84）：installNativeAndroidBridge / isCapacitorAndroid /
// isAndroidNativeRuntime 均要求 getPlatform()==='android' 或 isNativePlatform()===true；
// 为让 cookie/fetch/播放桥与 mod 清单全部装上，这里 getPlatform() 返回 'android'，
// isNativePlatform() 返回 true。window.electron 保持 undefined（前端均有 ?. 守卫）。
//

(function () {
  'use strict';

  if (window.__foliaShimInstalled) return;
  window.__foliaShimInstalled = true;

  // ---------------------------------------------------------------------------
  // 传输层
  // ---------------------------------------------------------------------------

  var NATIVE = !!(window.webkit &&
    window.webkit.messageHandlers &&
    window.webkit.messageHandlers.folia);

  var pending = new Map();
  var callId = 0;
  var BACKEND_BASE = String(window.__FOLIA_BACKEND_BASE__ || 'http://127.0.0.1:5098')
    .replace(/\/+$/, '');

  function resolveNative(id, payload) {
    var entry = pending.get(id);
    if (!entry) return;
    pending.delete(id);
    if (payload && payload.error) {
      entry.reject(new Error(String(payload.error)));
    } else {
      entry.resolve(payload || {});
    }
  }
  window.__foliaNativeResolve = resolveNative;

  function nativeCall(action, payload) {
    return new Promise(function (resolve, reject) {
      var id = 'f' + (++callId);
      var settled = false;
      var timer = setTimeout(function () {
        if (settled) return;
        settled = true;
        if (pending.delete(id)) reject(new Error('native bridge timeout: ' + action));
      }, 30000);
      pending.set(id, {
        resolve: function (p) { if (settled) return; settled = true; clearTimeout(timer); resolve(p); },
        reject: function (e) { if (settled) return; settled = true; clearTimeout(timer); reject(e); },
      });
      if (NATIVE) {
        window.webkit.messageHandlers.folia.postMessage({ action: action, id: id, payload: payload || {} });
      } else {
        Promise.resolve()
          .then(function () { return harnessFallback(action, payload || {}); })
          .then(function (p) { resolveNative(id, p); },
                function (e) { if (pending.delete(id)) reject(e); });
      }
    });
  }

  // ---------------------------------------------------------------------------
  // 编码辅助
  // ---------------------------------------------------------------------------

  function bytesToBase64(bytes) {
    var binary = '';
    for (var i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
    return btoa(binary);
  }

  function base64ToBytes(b64) {
    var binary = atob(b64 || '');
    var bytes = new Uint8Array(binary.length);
    for (var i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes;
  }

  function decodeText(b64) {
    return new TextDecoder().decode(base64ToBytes(b64));
  }

  function encodeText(text) {
    return bytesToBase64(new TextEncoder().encode(String(text || '')));
  }

  // ---------------------------------------------------------------------------
  // harness fallback（仅浏览器测试环境；原生环境不会走到这里）
  // ---------------------------------------------------------------------------

  function fallbackHttpRequest(opts) {
    var url = String(opts.url || '');
    if (/^\/\//.test(url)) url = location.protocol + url;
    else if (/^\//.test(url)) url = BACKEND_BASE + url;
    var method = (opts.method || 'GET').toUpperCase();
    var headers = opts.headers || {};
    var body = null;
    if (opts.bodyBase64) body = base64ToBytes(opts.bodyBase64);
    else if (opts.bodyText) body = new TextEncoder().encode(String(opts.bodyText));

    var init = { method: method, headers: headers, body: body };
    return fetch(url, init).then(function (resp) {
      return resp.arrayBuffer().then(function (buffer) {
        var list = [];
        resp.headers.forEach(function (value, name) { list.push({ name: name, value: value }); });
        return {
          status: resp.status,
          headers: list,
          bodyBase64: bytesToBase64(new Uint8Array(buffer)),
        };
      });
    });
  }

  function harnessFallback(action, payload) {
    switch (action) {
      case 'httpRequest':
        return fallbackHttpRequest(payload);
      case 'localAudioServerPort':
        return Promise.resolve({ port: 5098 });
      case 'registerRemoteAudio':
        return Promise.resolve({ url: payload.url });
      case 'cookiesGetAll':
        return Promise.resolve({ cookies: [] });
      case 'cookiesGetBatch':
        return Promise.resolve({ results: [] });
      case 'cookiesGet':
        return Promise.resolve({ cookie: null });
      case 'cookiesSet':
      case 'cookiesRemove':
      case 'cookiesRemoveBatch':
        return Promise.resolve({ ok: true, removed: 0 });
      case 'foliaModsList':
        return fetch('./mods/musicdl/mod.json')
          .then(function (r) { return r.json(); })
          .then(function (manifest) {
            return {
              mods: [{
                id: 'musicdl',
                dir: 'musicdl',
                manifest: JSON.stringify(manifest),
                digest: '',
                enabled: true,
                // 绝对 URL：Vite 产物的动态 import 会按 chunk 所在 /assets/ 解析相对路径，
                // 相对路径会被错误归到 /assets/mods/...，必须给完整地址。
                clientUrl: (location.origin || 'http://127.0.0.1:8123') + '/mods/musicdl/client.mjs',
                rootUrl: (location.origin || 'http://127.0.0.1:8123') + '/mods/musicdl',
                signature: { status: 'builtin' },
              }],
            };
          })
          .catch(function () { return { mods: [] }; });
      case 'foliaNodeReadData':
        return Promise.resolve({ json: '{}' });
      case 'foliaNodeWriteData':
        return Promise.resolve({ ok: true });
      case 'ensureServer':
        return Promise.resolve({ message: '正在启动本地音乐服务' });
      default:
        return Promise.resolve({ ok: true });
    }
  }

  // ---------------------------------------------------------------------------
  // FoliaNode 退化存储：localStorage（与 androidModsBridge.ts:573-591 兜底行为一致）
  // ---------------------------------------------------------------------------

  var FoliaNode = {
    readData: function (opts) {
      var modId = String((opts && opts.modId) || '');
      var kind = String((opts && opts.kind) || 'data');
      try {
        var raw = localStorage.getItem(nodeStorageKey(modId, kind));
        return Promise.resolve({ json: raw || '{}' });
      } catch (e) {
        return Promise.resolve({ json: '{}' });
      }
    },
    writeData: function (opts) {
      var modId = String((opts && opts.modId) || '');
      var kind = String((opts && opts.kind) || 'data');
      try {
        localStorage.setItem(nodeStorageKey(modId, kind), String((opts && opts.json) || '{}'));
      } catch (e) { /* 存储不可用 best-effort */ }
      return Promise.resolve({ ok: true });
    },
    status: function () { return Promise.resolve({ ok: true }); },
    rpc: function () { return Promise.resolve({}); },
    events: function () { return Promise.resolve({}); },
    reload: function () { return Promise.resolve({ ok: true }); },
    clearData: function () { return Promise.resolve({ ok: true }); },
    pushRuntimeSnapshot: function () { return Promise.resolve({ ok: true }); },
    modStates: function () { return Promise.resolve({ json: '{}' }); },
  };

  // ---------------------------------------------------------------------------
  // FoliaNative 插件
  // ---------------------------------------------------------------------------

  var mediaListeners = [];

  var FoliaNative = {
    // P0 网络出口
    httpRequest: function (opts) { return nativeCall('httpRequest', opts); },

    // P0 本地音频服务 / 远程音频代理
    localAudioServerPort: function () { return nativeCall('localAudioServerPort'); },
    registerRemoteAudio: function (opts) { return nativeCall('registerRemoteAudio', opts); },

    // Cookie
    cookiesGetAll: function (opts) { return nativeCall('cookiesGetAll', opts); },
    cookiesGetBatch: function (opts) { return nativeCall('cookiesGetBatch', opts); },
    cookiesGet: function (opts) { return nativeCall('cookiesGet', opts); },
    cookiesSet: function (opts) { return nativeCall('cookiesSet', opts); },
    cookiesRemove: function (opts) { return nativeCall('cookiesRemove', opts); },
    cookiesRemoveBatch: function (opts) { return nativeCall('cookiesRemoveBatch', opts); },

    // 本地曲库（MVP 空实现）
    scanLocalAudio: function () { return Promise.resolve({ tracks: [] }); },
    pickAudioFiles: function () { return Promise.resolve({ tracks: [] }); },
    pickAudioFolder: function () { return Promise.resolve({ tracks: [] }); },
    deleteImportedAudio: function () { return Promise.resolve({ deleted: [], failed: [] }); },
    copyLocalAudio: function () { return Promise.resolve({ copied: false }); },
    requestAllFilesAccess: function () { return Promise.resolve({ granted: false }); },

    // 播放状态 / 后台媒体控制
    updatePlaybackState: function (opts) { return nativeCall('updatePlaybackState', opts); },
    clearPlaybackState: function () { return nativeCall('clearPlaybackState'); },
    addListener: function (event, cb) {
      if (event === 'mediaAction' && typeof cb === 'function') mediaListeners.push(cb);
      return { remove: function () {
        var idx = mediaListeners.indexOf(cb);
        if (idx >= 0) mediaListeners.splice(idx, 1);
      } };
    },

    // 文件选择 / 导出 / 分享
    pickFile: function (opts) { return nativeCall('pickFile', opts); },
    saveTextFile: function (opts) { return nativeCall('saveTextFile', opts); },
    shareTextFile: function (opts) { return nativeCall('shareTextFile', opts); },

    // P2 占位（统一 generic ok，避免 Promise 悬挂）
    exitApp: function () { return Promise.resolve({}); },
    moveTaskToBack: function () { return Promise.resolve({}); },
    setKeepScreenOn: function (opts) { return Promise.resolve({ enabled: !!(opts && opts.enabled) }); },
    getPhoneFitLayout: function () { return Promise.resolve({ enabled: false, orientation: null }); },
    setPhoneFitLayout: function (opts) { return Promise.resolve({ enabled: !!(opts && opts.enabled), orientation: (opts && opts.orientation) || null }); },
    setAdaptiveLayout: function (opts) { return Promise.resolve({ enabled: !!(opts && opts.enabled) }); },
    getAdaptiveLayout: function () { return Promise.resolve({ enabled: false }); },
    getDisplayCutout: function () { return Promise.resolve({}); },
    setDisplayFrameRate: function () { return Promise.resolve({}); },
    getDisplayFrameRateInfo: function () { return Promise.resolve({}); },
    getDisplayFrameRateJournal: function () { return Promise.resolve({}); },
    sampleDisplayFrameRate: function () { return Promise.resolve({}); },
    getCrashDiagnostics: function () { return Promise.resolve({ history: [], heartbeat: null, previousHeartbeat: null, serviceHeartbeat: null, previousServiceHeartbeat: null }); },
    recordRuntimeDiagnostic: function () { return Promise.resolve({}); },
    clearCrashDiagnostics: function () { return Promise.resolve({}); },
    recordPlaybackHeartbeat: function () { return Promise.resolve({}); },
    getPlaybackDiagnostics: function () { return Promise.resolve({}); },
    deleteDiagnosticFiles: function () { return Promise.resolve({ deleted: 0 }); },
    getAppVersion: function () { return Promise.resolve({ version: '1.3.0', versionCode: 1 }); },
    spotifyStartLogin: function () { return Promise.resolve({}); },
    spotifyCancelLogin: function () { return Promise.resolve({}); },
    spotifyLoginStatus: function () { return Promise.resolve({ loggedIn: false }); },
    spotifyAccessToken: function () { return Promise.resolve({ token: null }); },
    spotifyLogout: function () { return Promise.resolve({}); },
    spotifyRequest: function () { return Promise.resolve({}); },
  };

  // Swift → Web 媒体动作入口：addListener 注册的回调在这里被触发。
  window.__foliaDispatchMediaAction = function (action, position) {
    var detail = { action: action };
    if (position != null) detail.position = position;
    mediaListeners.forEach(function (cb) {
      try { cb({ action: action, detail: detail }); } catch (e) { /* 单回调异常不影响其余 */ }
    });
  };

  // ---------------------------------------------------------------------------
  // FoliaMods 插件
  // ---------------------------------------------------------------------------

  var FoliaMods = {
    list: function () { return nativeCall('foliaModsList'); },
    importZip: function () { return Promise.resolve({ imported: null, canceled: true }); },
    remove: function () { return Promise.resolve({ deleted: false }); },
    setEnabled: function (opts) { return Promise.resolve({ enabled: !!(opts && opts.enabled) }); },
    dispose: function () { return Promise.resolve({}); },
    readFile: function () { return Promise.resolve({ content: null }); },
    installZipFromBase64: function () { return Promise.resolve({ ok: false }); },
  };

  // ---------------------------------------------------------------------------
  // FoliaMusicdlNative（非 Capacitor 全局接口，@JavascriptInterface 同形）
  // ---------------------------------------------------------------------------

  var FoliaMusicdlNative = {
    ensureServer: function () {
      nativeCall('ensureServer').catch(function () {});
      return '正在启动本地音乐服务';
    },
    importUpdatePackage: function () { return 'UNSUPPORTED'; },
    getUpdateImportStatus: function () { return 'CANCELED'; },
    shareFile: function (path) {
      nativeCall('shareFile', { path: path }).catch(function () {});
      return 'ok';
    },
  };

  // ---------------------------------------------------------------------------
  // CapacitorHttp 复用 httpRequest 出口；响应 data 按文本返回（JSON 尝试解析）
  // ---------------------------------------------------------------------------

  function capacitorHttpRequest(opts) {
    return nativeCall('httpRequest', {
      url: opts.url,
      method: opts.method || 'GET',
      headers: opts.headers || {},
      bodyText: opts.data != null ? JSON.stringify(opts.data) : '',
      timeoutMs: opts.readTimeout || opts.connectTimeout || 15000,
    }).then(function (resp) {
      var text = decodeText(resp.bodyBase64);
      var data = text;
      try { data = JSON.parse(text); } catch (e) { /* 保持文本 */ }
      return { status: resp.status, data: data, headers: resp.headers || [] };
    });
  }

  // ---------------------------------------------------------------------------
  // 未注册插件兜底 Proxy：方法调用返回 Promise.resolve({})，绝不悬挂
  // ---------------------------------------------------------------------------

  function makeNoopPlugin() {
    var methods = {};
    return new Proxy({}, {
      get: function (_target, prop) {
        if (prop === 'addListener' || prop === 'removeListener') {
          return function () { return { remove: function () {} }; };
        }
        if (typeof prop === 'string') {
          if (!methods[prop]) methods[prop] = function () { return Promise.resolve({}); };
          return methods[prop];
        }
        return undefined;
      },
    });
  }

  var Plugins = {
    FoliaNative: FoliaNative,
    FoliaMods: FoliaMods,
    FoliaNode: FoliaNode,
  };

  function registerPlugin(name) {
    return Plugins[name] || makeNoopPlugin(name);
  }

  // ---------------------------------------------------------------------------
  // 兼容打包进 bundle 的 @capacitor/core：
  // core 初始化时会在已有 Capacitor 对象上覆写 getPlatform/isNativePlatform/registerPlugin，
  // 平台判定依据 win.androidBridge / win.webkit.messageHandlers.bridge（见 core getPlatformId）。
  // 这里置位 androidBridge 让 core 判定为 android；并提供 nativePromise/nativeCallback 与
  // PluginHeaders，使 registerPlugin('FoliaMods'/'FoliaNode') 的代理方法回落到我方桥。
  // ---------------------------------------------------------------------------

  function nodeStorageKey(modId, kind) {
    return 'folia:mod:' + modId + ':' + kind;
  }

  function nativePromise(pluginName, method, options) {
    options = options || {};
    if (pluginName === 'FoliaMods') {
      if (method === 'list') return nativeCall('foliaModsList');
      return Promise.resolve({});
    }
    if (pluginName === 'FoliaNode') {
      if (method === 'readData') {
        try {
          var raw = localStorage.getItem(nodeStorageKey(options.modId, options.kind || 'data'));
          return Promise.resolve({ json: raw || '{}' });
        } catch (e) { return Promise.resolve({ json: '{}' }); }
      }
      if (method === 'writeData') {
        try {
          localStorage.setItem(nodeStorageKey(options.modId, options.kind || 'data'), String(options.json || '{}'));
        } catch (e) { /* best-effort */ }
        return Promise.resolve({ ok: true });
      }
      return Promise.resolve({});
    }
    return Promise.resolve({});
  }

  function nativeCallback(pluginName, method, options, callback) {
    nativePromise(pluginName, method, options).then(function (res) {
      if (typeof callback === 'function') callback(res);
    });
  }

  var PluginHeaders = [
    { name: 'FoliaMods', methods: [
      { name: 'list', rtype: 'promise' },
      { name: 'importZip', rtype: 'promise' },
      { name: 'remove', rtype: 'promise' },
      { name: 'setEnabled', rtype: 'promise' },
      { name: 'dispose', rtype: 'promise' },
      { name: 'readFile', rtype: 'promise' },
      { name: 'installZipFromBase64', rtype: 'promise' },
    ] },
    { name: 'FoliaNode', methods: [
      { name: 'status', rtype: 'promise' },
      { name: 'rpc', rtype: 'promise' },
      { name: 'events', rtype: 'promise' },
      { name: 'reload', rtype: 'promise' },
      { name: 'clearData', rtype: 'promise' },
      { name: 'readData', rtype: 'promise' },
      { name: 'writeData', rtype: 'promise' },
      { name: 'pushRuntimeSnapshot', rtype: 'promise' },
      { name: 'modStates', rtype: 'promise' },
    ] },
  ];

  // core 的 getPlatformId 优先检查 androidBridge；置位后 core 判定为 android。
  window.androidBridge = true;

  window.Capacitor = {
    getPlatform: function () { return 'android'; },
    isNativePlatform: function () { return true; },
    isNative: true,
    getPlatformVersion: function () { return '17.0'; },
    Plugins: Plugins,
    CapacitorHttp: { request: capacitorHttpRequest },
    registerPlugin: registerPlugin,
    addListener: function () { return { remove: function () {} }; },
    removeListener: function () {},
    convertFileSrc: function (path) { return path; },
    nativePlatform: true,
    nativePromise: nativePromise,
    nativeCallback: nativeCallback,
    PluginHeaders: PluginHeaders,
  };

  // 直挂全局，兼容直接读 window.FoliaNative 的调用路径。
  window.FoliaNative = FoliaNative;
  window.FoliaMods = FoliaMods;
  window.FoliaNode = FoliaNode;
  window.FoliaMusicdlNative = FoliaMusicdlNative;

  // ---------------------------------------------------------------------------
  // Service Worker：WKWebView / 测试浏览器均不承载 PWA SW，静默 no-op
  // ---------------------------------------------------------------------------

  if ('serviceWorker' in navigator) {
    var swNoop = {
      register: function () { return Promise.resolve({}); },
      getRegistration: function () { return Promise.resolve(null); },
      getRegistrations: function () { return Promise.resolve([]); },
      ready: Promise.resolve(null),
      addEventListener: function () {},
      removeEventListener: function () {},
    };
    try {
      Object.defineProperty(navigator, 'serviceWorker', { value: swNoop, configurable: true });
    } catch (e) {
      navigator.serviceWorker = swNoop;
    }
  }

  // ---------------------------------------------------------------------------
  // 低电量钩子：原生广播经 __foliaSetLowPower 降级动画；harness 下默认关闭
  // ---------------------------------------------------------------------------

  var lowPowerStyle = document.createElement('style');
  lowPowerStyle.textContent =
    '.folia-low-power *, .folia-low-power *::before, .folia-low-power *::after {' +
    'animation-duration: 0.01ms !important; transition-duration: 0.01ms !important; }';
  function installLowPowerStyle() {
    var host = document.head || document.documentElement;
    if (host) {
      host.appendChild(lowPowerStyle);
    } else if (document.addEventListener) {
      document.addEventListener('DOMContentLoaded', function () {
        if (document.head) document.head.appendChild(lowPowerStyle);
      });
    }
  }
  installLowPowerStyle();

  window.__foliaSetLowPower = function (on) {
    try {
      if (document.body) document.body.classList.toggle('folia-low-power', !!on);
    } catch (e) { /* body 尚未就绪时忽略 */ }
  };
})();
