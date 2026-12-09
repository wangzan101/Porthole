// 七个镜头。每个镜头内的帧号从 0 开始（30 帧 = 1 秒）。
import React from "react";
import { AbsoluteFill, Img, interpolate, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import {
  ACCENT,
  Background,
  ChatScreen,
  FONT,
  HomeScreen,
  Keycap,
  MirrorWindow,
  SceneFrame,
  Toast,
  WALLPAPERS,
  WifiGlyph,
  fade,
  useLayout,
  usePop,
} from "./ui";

const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

// 1. 开头钩子：先抛问题，再给答案。
export const Hook: React.FC = () => {
  const { vertical } = useLayout();
  const a = usePop(0), b = usePop(16), c = usePop(42, 11);
  const line = (p: number): React.CSSProperties => ({ opacity: p, transform: `translateY(${(1 - p) * 40}px)` });
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", fontFamily: FONT, textAlign: "center" }}>
      <div style={{ ...line(a), color: "rgba(235,235,245,0.6)", fontSize: vertical ? 62 : 58 }}>Mac 能镜像 iPhone</div>
      <div style={{ ...line(b), color: "white", fontSize: vertical ? 112 : 104, fontWeight: 800, marginTop: 30 }}>那安卓手机呢？</div>
      <div style={{ ...line(c), color: ACCENT, fontSize: vertical ? 112 : 104, fontWeight: 800, marginTop: 18 }}>现在也可以了。</div>
    </AbsoluteFill>
  );
};

// 2. 插上线，窗口自己弹出来。
export const PlugIn: React.FC = () => {
  const frame = useCurrentFrame();
  const toast = usePop(6);
  const win = usePop(22, 13);
  const icons = interpolate(frame, [40, 75], [0, 1], clamp);
  return (
    <SceneFrame title="插上线，画面自动弹出" sub="不用开终端、不用敲命令">
      <div style={{ position: "absolute", left: 220, top: 100, transform: `scale(${0.6 + 0.4 * win})`, opacity: win, transformOrigin: "center top" }}>
        <MirrorWindow height={1170}>
          <HomeScreen appear={icons} />
        </MirrorWindow>
      </div>
      <div style={{ position: "absolute", left: 180, top: 0, zIndex: 2 }}>
        <Toast
          progress={toast}
          title="已连接「我的手机」"
          body="USB · 正在打开镜像窗口"
          icon={<Img src={staticFile("icon.png")} style={{ width: 64, height: 64 }} />}
        />
      </div>
    </SceneFrame>
  );
};

const KEYS = ["A", "S", "D", "F", "J", "K", "L"];

// 3. 用 Mac 键盘打字回消息。
export const Typing: React.FC = () => {
  const frame = useCurrentFrame();
  const message = "定了！七点老地方见 👋";
  const chars = Array.from(message);
  const typedCount = Math.floor(interpolate(frame, [22, 92], [0, chars.length], clamp));
  const sent = frame >= 112;
  const typed = sent ? "" : chars.slice(0, typedCount).join("");
  // 每打一个字，随便亮一个键；发送时按回车。
  const typing = frame >= 22 && frame < 92;
  const lit = typing ? KEYS[Math.floor(frame / 3) % KEYS.length] : "";
  const enter = interpolate(frame, [104, 108, 114], [0, 1, 0], clamp);
  return (
    <SceneFrame title="用 Mac 键盘直接回消息" sub="打字、⌘C ⌘V ⌘Z 都照常用">
      <div style={{ position: "absolute", left: 220, top: 0 }}>
        <MirrorWindow height={1080}>
          <ChatScreen
            typed={typed}
            bubbles={[
              { me: false, text: "今晚吃饭的地方定了吗？" },
              { me: true, text: message, at: 112 },
            ]}
          />
        </MirrorWindow>
      </div>
      <div style={{ position: "absolute", left: 0, right: 0, top: 1140, display: "flex", justifyContent: "center", gap: 18 }}>
        {KEYS.slice(0, 5).map((k) => (
          <Keycap key={k} label={k} pressed={k === lit ? 1 : 0} />
        ))}
        <Keycap label="return" wide={1.9} pressed={enter} />
      </div>
    </SceneFrame>
  );
};

// 4. 剪贴板互通：Mac 上复制，手机里粘贴。
export const Clipboard: React.FC = () => {
  const frame = useCurrentFrame();
  const card = usePop(0);
  const select = interpolate(frame, [12, 30], [0, 1], clamp);
  const cmdC = interpolate(frame, [34, 38, 46], [0, 1, 0], clamp);
  const fly = interpolate(frame, [48, 74], [0, 1], { ...clamp, easing: (t) => 1 - Math.pow(1 - t, 3) });
  const cmdV = interpolate(frame, [78, 82, 90], [0, 1, 0], clamp);
  const pasted = frame >= 84;
  const sent = frame >= 104;
  const text = "会议室 B 座 302，下午三点";
  const showV = frame >= 60;
  return (
    <SceneFrame title="剪贴板两边互通" sub="Mac 上复制，手机里直接粘贴">
      <div style={{ position: "absolute", left: 400, top: 130 }}>
        <MirrorWindow height={1110}>
          <ChatScreen
            typed={pasted && !sent ? text : ""}
            bubbles={[
              { me: false, text: "开会地址发我一下？" },
              { me: true, text, at: 104 },
            ]}
          />
        </MirrorWindow>
      </div>
      {/* Mac 上的一段文字 */}
      <div
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: 560,
          padding: "26px 30px",
          borderRadius: 24,
          background: "#FFFFFF",
          fontFamily: FONT,
          boxShadow: "0 30px 70px rgba(0,0,0,0.5)",
          opacity: card,
          transform: `translateY(${(1 - card) * 30}px)`,
          zIndex: 2,
        }}
      >
        <div style={{ fontSize: 20, color: "#8E8E93", marginBottom: 10 }}>Mac 上的笔记</div>
        <div style={{ fontSize: 30, color: "#111", lineHeight: 1.5 }}>
          <span style={{ background: `linear-gradient(90deg, rgba(10,132,255,0.32) ${select * 100}%, transparent ${select * 100}%)` }}>
            {text}
          </span>
        </div>
      </div>
      {/* 复制出去的文字飞向手机 */}
      {fly > 0 && fly < 1 ? (
        <div
          style={{
            position: "absolute",
            left: interpolate(fly, [0, 1], [60, 520]),
            top: interpolate(fly, [0, 1], [110, 1010]),
            padding: "12px 20px",
            borderRadius: 18,
            background: ACCENT,
            color: "white",
            fontFamily: FONT,
            fontSize: 24,
            transform: `scale(${1 - fly * 0.3})`,
            opacity: 1 - fly * 0.2,
            zIndex: 3,
            boxShadow: "0 12px 30px rgba(10,132,255,0.5)",
          }}
        >
          {text}
        </div>
      ) : null}
      <div style={{ position: "absolute", left: 20, top: 1150, display: "flex", gap: 16, zIndex: 2 }}>
        <Keycap label="⌘" pressed={showV ? cmdV : cmdC} />
        <Keycap label={showV ? "V" : "C"} pressed={showV ? cmdV : cmdC} />
      </div>
    </SceneFrame>
  );
};

// 5. 切换无线 + 多台手机。
export const Wireless: React.FC = () => {
  const frame = useCurrentFrame();
  const toast = usePop(8);
  const second = usePop(52, 15);
  const wifi = frame >= 26;
  return (
    <SceneFrame title="拔掉线也能用" sub="一键切换无线，多台手机同时镜像">
      <div style={{ position: "absolute", left: 470, top: 150, opacity: second, transform: `translateX(${(1 - second) * 260}px)` }}>
        <MirrorWindow name="备用机" wifi width={500} height={1040}>
          <HomeScreen wallpaper={WALLPAPERS.ocean} />
        </MirrorWindow>
      </div>
      <div style={{ position: "absolute", left: 60 - second * 20, top: 190, transform: `scale(${1 - second * 0.06})`, transformOrigin: "left top" }}>
        <MirrorWindow wifi={wifi} width={520} height={1070}>
          <HomeScreen />
        </MirrorWindow>
      </div>
      <div style={{ position: "absolute", left: 180, top: 0, zIndex: 3 }}>
        <Toast
          progress={toast}
          title="已切换为无线连接"
          body="现在可以拔掉数据线了"
          icon={
            <div style={{ width: 64, height: 64, borderRadius: 16, background: ACCENT, display: "flex", alignItems: "center", justifyContent: "center" }}>
              <WifiGlyph size={38} />
            </div>
          }
        />
      </div>
    </SceneFrame>
  );
};

// 6. 真机实拍：README 里那张桌面照片，慢慢平移。
export const RealShot: React.FC = () => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const { vertical, width, height } = useLayout();
  const t = interpolate(frame, [0, durationInFrames], [0, 1]);
  const caption = (
    <div style={{ fontFamily: FONT, opacity: fade(frame, 0, 10) }}>
      <div style={{ display: "inline-block", padding: "8px 18px", borderRadius: 12, background: ACCENT, color: "white", fontSize: 30, fontWeight: 600 }}>
        真机实拍
      </div>
      <div style={{ color: "white", fontSize: vertical ? 76 : 64, fontWeight: 700, marginTop: 20 }}>像 Mac 自带的 App 一样</div>
      <div style={{ color: "rgba(235,235,245,0.7)", fontSize: vertical ? 40 : 34, marginTop: 14 }}>独立窗口 · 菜单栏 · 快捷键 · 低延迟</div>
    </div>
  );
  if (vertical) {
    // 竖屏：裁成高图，从左往右平移，先看到 iPhone 镜像，再看到 Porthole。
    const h = 1240, w = (h * 2400) / 1350;
    const x = interpolate(t, [0, 1], [-(w - 1000) * 0.15, -(w - 1000) * 0.75]);
    return (
      <AbsoluteFill>
        <div style={{ position: "absolute", top: 170, left: 60, right: 60, textAlign: "center" }}>{caption}</div>
        <div style={{ position: "absolute", top: 560, left: 40, width: 1000, height: h, borderRadius: 36, overflow: "hidden", boxShadow: "0 30px 80px rgba(0,0,0,0.6)" }}>
          <Img src={staticFile("hero.jpg")} style={{ position: "absolute", height: h, width: w, left: x, top: 0 }} />
        </div>
      </AbsoluteFill>
    );
  }
  const s = interpolate(t, [0, 1], [1.02, 1.1]);
  return (
    <AbsoluteFill>
      <Img src={staticFile("hero.jpg")} style={{ width, height, objectFit: "cover", transform: `scale(${s})` }} />
      <AbsoluteFill style={{ background: "linear-gradient(0deg, rgba(0,0,0,0.88) 0%, rgba(0,0,0,0.55) 30%, rgba(0,0,0,0) 60%)" }} />
      <div style={{ position: "absolute", left: 110, bottom: 80, textShadow: "0 2px 18px rgba(0,0,0,0.6)" }}>{caption}</div>
    </AbsoluteFill>
  );
};

// 7. 结尾：图标、名字、怎么找到它。
export const EndCard: React.FC = () => {
  const { vertical } = useLayout();
  const icon = usePop(0, 12);
  const name = usePop(10);
  const pills = usePop(22);
  const cta = usePop(34);
  const k = vertical ? 1 : 0.82;
  const pill: React.CSSProperties = {
    padding: `${12 * k}px ${26 * k}px`,
    borderRadius: 999,
    background: "rgba(255,255,255,0.1)",
    border: "1px solid rgba(255,255,255,0.18)",
    color: "white",
    fontSize: 32 * k,
  };
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center", fontFamily: FONT, textAlign: "center" }}>
      <Img
        src={staticFile("icon.png")}
        style={{ width: 280 * k, height: 280 * k, transform: `scale(${icon})`, filter: "drop-shadow(0 30px 60px rgba(10,132,255,0.35))" }}
      />
      <div style={{ opacity: name, transform: `translateY(${(1 - name) * 30}px)` }}>
        <div style={{ color: "white", fontSize: 120 * k, fontWeight: 800, marginTop: 30 * k, letterSpacing: 2 }}>Porthole</div>
        <div style={{ color: "rgba(235,235,245,0.75)", fontSize: 46 * k, marginTop: 10 }}>苹果的 iPhone 镜像，安卓手机也能用上</div>
      </div>
      <div style={{ display: "flex", gap: 18, marginTop: 50 * k, opacity: pills, transform: `translateY(${(1 - pills) * 20}px)` }}>
        <div style={pill}>免费开源</div>
        <div style={pill}>macOS 15+</div>
        <div style={pill}>已通过 Apple 公证</div>
      </div>
      <div style={{ marginTop: 70 * k, opacity: cta, transform: `scale(${0.9 + 0.1 * cta})` }}>
        <div style={{ display: "inline-block", padding: `${22 * k}px ${54 * k}px`, borderRadius: 26, background: "white", color: "#111", fontSize: 48 * k, fontWeight: 700 }}>
          GitHub 搜索 Porthole
        </div>
        <div style={{ color: "rgba(235,235,245,0.55)", fontSize: 32 * k, marginTop: 26 * k }}>github.com/wangzan101/Porthole</div>
      </div>
    </AbsoluteFill>
  );
};

export const SCENES: { id: string; frames: number; C: React.FC }[] = [
  { id: "hook", frames: 84, C: Hook },
  { id: "plug", frames: 120, C: PlugIn },
  { id: "typing", frames: 150, C: Typing },
  { id: "clipboard", frames: 135, C: Clipboard },
  { id: "wireless", frames: 120, C: Wireless },
  { id: "real", frames: 105, C: RealShot },
  { id: "end", frames: 126, C: EndCard },
];

export { Background };
