// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: specs/*.json (run `node scripts/codegen.mjs`).

export type BaquiaLangCode = 'es' | 'en' | 'pt';

export function resolveBaquiaLang(raw?: string | null): BaquiaLangCode {
  const norm = String(raw || '').trim().toLowerCase();
  if (norm.startsWith('en')) return 'en';
  if (norm.startsWith('pt')) return 'pt';
  return 'es';
}

export const BAQUIA_SHARED_STRINGS = {
  "settingsTitle": {
    "es": "Ajustes",
    "en": "Settings",
    "pt": "Configurações"
  },
  "settingsSearchHint": {
    "es": "Buscar un ajuste...",
    "en": "Search a setting...",
    "pt": "Buscar uma configuração..."
  },
  "settingsNoResults": {
    "es": "No encontramos ajustes que coincidan.",
    "en": "No matching settings found.",
    "pt": "Nenhuma configuração encontrada."
  },
  "saveAction": {
    "es": "Guardar",
    "en": "Save",
    "pt": "Salvar"
  },
  "cancelAction": {
    "es": "Cancelar",
    "en": "Cancel",
    "pt": "Cancelar"
  },
  "confirmAction": {
    "es": "Confirmar",
    "en": "Confirm",
    "pt": "Confirmar"
  },
  "closeAction": {
    "es": "Cerrar",
    "en": "Close",
    "pt": "Fechar"
  },
  "resetAction": {
    "es": "Restablecer",
    "en": "Reset",
    "pt": "Redefinir"
  },
  "retryAction": {
    "es": "Reintentar",
    "en": "Retry",
    "pt": "Tentar novamente"
  },
  "profileSoft": {
    "es": "Suave",
    "en": "Soft",
    "pt": "Suave"
  },
  "profileMedium": {
    "es": "Medio",
    "en": "Medium",
    "pt": "Médio"
  },
  "profileIntense": {
    "es": "Intenso",
    "en": "Intense",
    "pt": "Intenso"
  },
  "languageLabel": {
    "es": "Idioma",
    "en": "Language",
    "pt": "Idioma"
  },
  "languageAuto": {
    "es": "Automático (sistema)",
    "en": "Automatic (system)",
    "pt": "Automático (sistema)"
  },
  "unitsLabel": {
    "es": "Unidades de distancia",
    "en": "Distance units",
    "pt": "Unidades de distância"
  },
  "unitsMetric": {
    "es": "Métrico (m / km)",
    "en": "Metric (m / km)",
    "pt": "Métrico (m / km)"
  },
  "unitsImperial": {
    "es": "Imperial (ft / mi)",
    "en": "Imperial (ft / mi)",
    "pt": "Imperial (ft / mi)"
  },
  "cloudBackupTitle": {
    "es": "Copia de seguridad en la nube",
    "en": "Cloud backup",
    "pt": "Backup na nuvem"
  },
  "cloudBackupSave": {
    "es": "Guardar en la nube",
    "en": "Save to cloud",
    "pt": "Salvar na nuvem"
  },
  "cloudBackupRestore": {
    "es": "Restaurar desde la nube",
    "en": "Restore from cloud",
    "pt": "Restaurar da nuvem"
  },
  "exportJsonAction": {
    "es": "Exportar archivo (.json)",
    "en": "Export file (.json)",
    "pt": "Exportar arquivo (.json)"
  },
  "importJsonAction": {
    "es": "Importar archivo (.json)",
    "en": "Import file (.json)",
    "pt": "Importar arquivo (.json)"
  },
  "sessionExpiredReconnect": {
    "es": "Tu sesión venció. Volvé a iniciar sesión con Google.",
    "en": "Your session expired. Sign in with Google again.",
    "pt": "Sua sessão expirou. Faça login novamente com o Google."
  },
  "ecosystemTitle": {
    "es": "Ecosistema Baquía",
    "en": "Baquía Ecosystem",
    "pt": "Ecossistema Baquía"
  },
  "rateAppTitle": {
    "es": "¿Te gustó nuestra app? ¡Valoranos!",
    "en": "Enjoying the app? Rate us!",
    "pt": "Gostou do app? Avalie-nos!"
  },
  "rateAppSubtitle": {
    "es": "Tu reseña ayuda a que más personas descubran el ecosistema Baquía.",
    "en": "Your review helps more drivers discover the Baquía ecosystem.",
    "pt": "Sua avaliação ajuda mais pessoas a conhecerem o ecossistema Baquía."
  },
  "replayGuideAction": {
    "es": "Repetir guía rápida",
    "en": "Replay quick guide",
    "pt": "Repetir guia rápido"
  },
  "backExitPressAgain": {
    "es": "Tocá Atrás nuevamente para salir.",
    "en": "Press Back again to exit.",
    "pt": "Toque em Voltar novamente para sair."
  },
  "backExitDialogTitle": {
    "es": "¿Salir de la aplicación?",
    "en": "Exit application?",
    "pt": "Sair do aplicativo?"
  },
  "backExitDialogBody": {
    "es": "Confirmá si deseás cerrar la aplicación ahora.",
    "en": "Confirm if you want to close the app now.",
    "pt": "Confirme se deseja fechar o aplicativo agora."
  },
  "backExitConfirmAction": {
    "es": "Salir",
    "en": "Exit",
    "pt": "Sair"
  },
  "oledAutoDimHint": {
    "es": "Pantalla atenuada para cuidar el panel OLED · Tocá para reactivar",
    "en": "Screen dimmed to protect OLED display · Tap to wake",
    "pt": "Tela escurecida para proteger o painel OLED · Toque para reativar"
  },
  "legalDisclaimerTitle": {
    "es": "Aviso orientativo",
    "en": "Informational notice",
    "pt": "Aviso orientativo"
  },
  "legalDisclaimerBody": {
    "es": "La información, alertas y mapas de Baquía tienen carácter estrictamente orientativo. Respetá siempre la señalización vigente en la vía pública, las normas de tránsito y tu atención al conducir.",
    "en": "Baquía information, alerts, and maps are strictly informational. Always obey posted road signs, traffic laws, and keep your full attention on the road.",
    "pt": "As informações, alertas e mapas do Baquía são estritamente orientativos. Respeite sempre a sinalização vigente na via pública, as leis de trânsito e mantenha total atenção ao dirigir."
  },
  "legalAcceptAction": {
    "es": "Entendido",
    "en": "Got it",
    "pt": "Entendi"
  },
  "mapillaryAttributionText": {
    "es": "Imágenes y detecciones callejeras: Mapillary (CC BY-SA 4.0)",
    "en": "Street-level imagery & detections: Mapillary (CC BY-SA 4.0)",
    "pt": "Imagens e detecções de rua: Mapillary (CC BY-SA 4.0)"
  },
  "osmAttributionText": {
    "es": "Datos cartográficos: OpenStreetMap (ODbL)",
    "en": "Map data: OpenStreetMap (ODbL)",
    "pt": "Dados cartográficos: OpenStreetMap (ODbL)"
  },
  "diagnosticsTitle": {
    "es": "Diagnóstico del dispositivo",
    "en": "Device diagnostics",
    "pt": "Diagnóstico do dispositivo"
  },
  "oemBatteryGuideAction": {
    "es": "Revisar ahorro de batería",
    "en": "Check battery optimization",
    "pt": "Verificar economia de bateria"
  },
  "offlineModeLabel": {
    "es": "Modo sin conexión",
    "en": "Offline mode",
    "pt": "Modo offline"
  },
  "wifiOnlyDownloadsLabel": {
    "es": "Solo Wi-Fi para descargas pesadas",
    "en": "Wi-Fi only for heavy downloads",
    "pt": "Somente Wi-Fi para downloads pesados"
  },
  "nightQuietHoursLabel": {
    "es": "Horas silenciosas nocturnas",
    "en": "Night quiet hours",
    "pt": "Horário silencioso noturno"
  }
} as const;
export type BaquiaSharedStringKey = keyof typeof BAQUIA_SHARED_STRINGS;

export function getBaquiaSharedString(
  key: BaquiaSharedStringKey,
  lang: BaquiaLangCode,
): string {
  const entry = BAQUIA_SHARED_STRINGS[key];
  switch (lang) {
    case 'en':
      return entry.en;
    case 'pt':
      return entry.pt;
    case 'es':
    default:
      return entry.es;
  }
}
