/**
 * 原生层错误文案 → 用户可读中文。
 *
 * **为什么需要这一层**：`native/core` 里的传输层错误串是给开发者看的英文技术描述
 * （`Read timeout`、`TLS handshake failed: -0x2700`、`TCP connect failed: timeout after 8s`…），
 * 页面过去把 `NativeResult.message` 原样塞进 `EmptyState`，电视上就出现
 * 「TLS read timeout」这种坐在沙发上的用户完全无法理解、也不知道下一步该做什么的提示
 * （v1001078 TCL 实机走查发现）。
 *
 * 收敛点放在 `JellyfinNative.parseResult`：一处翻译，全部页面受益。
 * 翻译**只做「技术串 → 人话」的映射**，不改写服务端返回的业务文案（那部分由各页面自己组织）。
 * 认不出来的串原样返回 —— 宁可露出原文，也不要把问题伪装成一句笼统的「操作失败」，
 * 否则真出故障时既没线索也没法报障。
 */
export class NativeError {
  /**
   * 把底层错误串翻译成用户可读文案。
   *
   * @param raw 原生层 `message` 原文（也可能是服务端业务文案，此时原样返回）
   * @returns 用户可读中文；无法识别时返回原串
   */
  static toUserMessage(raw: string): string {
    if (raw === undefined || raw === null || raw.length === 0) {
      return '';
    }
    const text: string = raw;

    // ── 超时类 ────────────────────────────────────────────────────────────
    // 顺序要紧：`TLS read timeout` 同时含 `read timeout` 语义，先判 TLS 前缀更准确
    if (text.indexOf('TLS handshake timeout') >= 0) {
      return '与服务器建立安全连接超时，请检查网络后重试';
    }
    if (text.indexOf('TLS read timeout') >= 0 || text.indexOf('TLS write timeout') >= 0) {
      return '服务器响应超时，请检查网络后重试';
    }
    if (text.indexOf('TCP connect failed: timeout') >= 0) {
      return '连接服务器超时，请确认电视与服务器在同一网络、地址填写正确';
    }
    if (text.indexOf('Read timeout') >= 0 || text.indexOf('Send timeout') >= 0) {
      return '服务器响应超时，请检查网络后重试';
    }

    // ── 连接类 ────────────────────────────────────────────────────────────
    if (text.indexOf('TCP connect failed') >= 0) {
      return '无法连接服务器，请检查网络与服务器地址';
    }
    if (text.indexOf('Empty HTTPS response') >= 0) {
      return '服务器没有返回任何内容，请稍后重试';
    }
    if (text.indexOf('Response too large') >= 0) {
      return '服务器返回的内容过大，已中止本次请求';
    }

    // ── TLS / 证书类 ──────────────────────────────────────────────────────
    if (text.indexOf('TLS handshake failed') >= 0) {
      return '安全连接建立失败：服务器证书可能不受信任，或地址不是 HTTPS 服务';
    }
    if (text.indexOf('TLS SNI failed') >= 0 || text.indexOf('TLS setup failed') >= 0) {
      return '安全连接初始化失败，请确认服务器地址与端口正确';
    }
    if (text.indexOf('TLS write failed') >= 0 || text.indexOf('TLS read failed') >= 0) {
      return '安全连接中断，请稍后重试';
    }
    if (text.indexOf('TLS session not open') >= 0) {
      return '安全连接尚未建立，请重试';
    }
    if (text.indexOf('TLS RNG init failed') >= 0 || text.indexOf('TLS config failed') >= 0) {
      return '设备的安全模块初始化失败，请重启应用后重试';
    }
    // 原生侧已经是中文的这条（CA 根证书未加载）直接透传，保留括号里的排查线索
    if (text.indexOf('HTTPS 不可用') >= 0) {
      return text;
    }

    // ── 服务器地址规范化 ──────────────────────────────────────────────────
    if (text.indexOf('Invalid URL: missing scheme') >= 0) {
      return '服务器地址缺少协议头，请以 http:// 或 https:// 开头';
    }
    if (text.indexOf('Unsupported URL scheme') >= 0) {
      return '只支持 http:// 与 https:// 两种服务器地址';
    }
    if (text.indexOf('Invalid URL: empty host') >= 0) {
      return '服务器地址缺少主机名，请检查填写是否完整';
    }
    if (text.indexOf('Invalid URL port') >= 0) {
      return '服务器地址的端口不合法';
    }

    // ── 桥接层自身 ────────────────────────────────────────────────────────
    if (text === 'invalid response') {
      return '服务器返回了无法识别的响应';
    }
    if (text.indexOf(' unavailable') > 0 && text.indexOf(' ') === text.lastIndexOf(' ')) {
      return '本机功能模块不可用，请重启应用后重试';
    }
    return raw;
  }

  /**
   * 需要给用户一个"下一步动作"时的短提示（用于 notice/Toast 一类单行提示）。
   * 目前与 `toUserMessage` 同义，单独留出入口是为了将来把动作文案与正文分开。
   */
  static hint(raw: string): string {
    return NativeError.toUserMessage(raw);
  }
}
