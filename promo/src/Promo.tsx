// 整条片子：背景一直在，镜头依次播放，每个镜头头尾各淡入淡出 8 帧。
import React from "react";
import { AbsoluteFill, Sequence, interpolate, useCurrentFrame, useVideoConfig } from "remotion";
import { Background, SCENES } from "./scenes";

export const TOTAL_FRAMES = SCENES.reduce((n, s) => n + s.frames, 0);

const Fade: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const o = interpolate(frame, [0, 8, durationInFrames - 8, durationInFrames], [0, 1, 1, 0], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return <AbsoluteFill style={{ opacity: o }}>{children}</AbsoluteFill>;
};

export const Promo: React.FC = () => {
  let from = 0;
  return (
    <AbsoluteFill>
      <Background />
      {SCENES.map(({ id, frames, C }) => {
        const start = from;
        from += frames;
        return (
          <Sequence key={id} from={start} durationInFrames={frames} name={id}>
            <Fade>
              <C />
            </Fade>
          </Sequence>
        );
      })}
    </AbsoluteFill>
  );
};
