/**
 * Nightmare for HarmonyOS — system TTS (Core Speech Kit).
 * Offline speech synthesis for the `ai.tts` node. No permission required.
 */
import { textToSpeech } from '@kit.CoreSpeechKit';

export class Tts {
  private static engine: textToSpeech.TextToSpeechEngine | undefined = undefined;
  private static lang: string = '';

  private static async ensure(language: string): Promise<textToSpeech.TextToSpeechEngine> {
    const want: string = language === 'English' ? 'en-US' : 'zh-CN';
    if (Tts.engine !== undefined && Tts.lang === want) {
      return Tts.engine;
    }
    if (Tts.engine !== undefined) {
      try {
        Tts.engine.shutdown();
      } catch (e) {
        // ignore
      }
      Tts.engine = undefined;
    }
    const params: textToSpeech.CreateEngineParams = {
      language: want,
      person: want === 'zh-CN' ? 13 : 0,
      online: 1
    };
    const engine: textToSpeech.TextToSpeechEngine = await textToSpeech.createEngine(params);
    engine.setListener({
      onStart: (requestId: string): void => {
      },
      onComplete: (requestId: string): void => {
      },
      onStop: (requestId: string): void => {
      },
      onError: (requestId: string, errorCode: number, errorMessage: string): void => {
        console.error(`[tts] ${requestId} ${errorCode} ${errorMessage}`);
      }
    });
    Tts.engine = engine;
    Tts.lang = want;
    return engine;
  }

  static async speak(text: string, language: string): Promise<void> {
    if (text.length === 0) {
      throw new Error('没有可朗读的文本');
    }
    const engine: textToSpeech.TextToSpeechEngine = await Tts.ensure(language);
    const params: textToSpeech.SpeakParams = { requestId: `nm-${Date.now()}` };
    engine.speak(text, params);
  }

  static shutdown(): void {
    if (Tts.engine !== undefined) {
      try {
        Tts.engine.shutdown();
      } catch (e) {
        // ignore
      }
      Tts.engine = undefined;
    }
  }
}
