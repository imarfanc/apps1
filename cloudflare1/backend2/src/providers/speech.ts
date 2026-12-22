import { gemini } from "./request.ts";

export const model = "gemini-3.8-flash-lite-tts";
export const voices = ["Kore", "Aoede", "Charon", "Puck", "Zephyr", "Fenrir"];
export interface Speech { text: string; voice: string; style: string }

export function speak({ text, voice, style }: Speech, key: string) {
  return gemini(key, {
    model, input: [{ type: "user_input", content: [{ type: "text", text,
      ...(style && { annotations: [{ type: "speech_metadata", style }] }) }] }],
    response_format: { type: "audio", mime_type: "audio/wav" },
    generation_config: { speech_config: [{ voice }] },
  }, blocks => {
    const audio = blocks.findLast(b => b.type === "audio");
    if (!audio?.data || (audio.mime_type && audio.mime_type !== "audio/wav")) throw new Error();
    return Uint8Array.fromBase64(audio.data);
  });
}
