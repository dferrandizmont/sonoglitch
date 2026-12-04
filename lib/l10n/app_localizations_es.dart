// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get settingsVolumeButtonsTitle => 'Botones de volumen';

  @override
  String get settingsVolumeButtonsSubtitle =>
      'Pulsa subir o bajar volumen para hacer la foto.';

  @override
  String get settingsContextLineTitle => 'Línea de contexto';

  @override
  String get settingsContextLineSubtitle =>
      'Añade la fecha, dirección y presión de la toma a Banda de sonido y Póster.';

  @override
  String get viewfinderMomentTooltip =>
      'Disparo auto: hace la foto con un ruido fuerte o un movimiento brusco';

  @override
  String get viewfinderMomentArmed =>
      'Esperando un ruido fuerte o un movimiento brusco';

  @override
  String stylePickCalmBright(String style) {
    return 'Calma y mucha luz: $style';
  }

  @override
  String stylePickCalmDark(String style) {
    return 'Calma y poca luz: $style';
  }

  @override
  String stylePickLoud(String style) {
    return 'Lugar ruidoso: $style';
  }

  @override
  String stylePickMoving(String style) {
    return 'En movimiento: $style';
  }

  @override
  String stylePickMixed(String style) {
    return 'Ambiente variado: $style';
  }

  @override
  String get onboardingHeadline =>
      'Una cámara que deja que el lugar deforme la foto';

  @override
  String get onboardingIdea =>
      'El ruido, la luz y el movimiento que te rodean se miden y se usan para deformar la imagen.';

  @override
  String get onboardingPrivacy =>
      'Nunca se graba audio. Solo se lee el nivel de volumen, en memoria, y nunca sale del teléfono.';

  @override
  String get onboardingGrant => 'Permitir cámara y micrófono';

  @override
  String get onboardingCameraDenied =>
      'El permiso de cámara hace falta para hacer fotos.';

  @override
  String get onboardingMicrophoneDeniedNotice =>
      'Sin micrófono: el ruido se queda en cero y la foto solo muestra la luz y el movimiento.';

  @override
  String get onboardingPermanentlyDenied =>
      'Permiso denegado. Actívalo en los ajustes del sistema para continuar.';

  @override
  String get onboardingOpenSettings => 'Abrir ajustes del sistema';

  @override
  String get onboardingContinue => 'Continuar';

  @override
  String get onboardingSkip => 'Continuar sin micrófono';

  @override
  String get viewfinderShutterTooltip => 'Hacer una foto';

  @override
  String get viewfinderFlipTooltip => 'Cambiar de cámara';

  @override
  String get viewfinderTorchTooltip => 'Linterna';

  @override
  String viewfinderZoomTooltip(String zoom, String target) {
    return 'Zoom $zoom. Toca para ir a $target';
  }

  @override
  String viewfinderTimerTooltip(String current, String target) {
    return 'Temporizador: $current. Toca para cambiar a $target';
  }

  @override
  String get viewfinderTimerOff => 'desactivado';

  @override
  String viewfinderTimerSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds segundos',
      one: '1 segundo',
    );
    return '$_temp0';
  }

  @override
  String get viewfinderTimerCancel => 'Cancelar el temporizador';

  @override
  String viewfinderTimerCountdown(int seconds) {
    return 'Foto en $seconds segundos';
  }

  @override
  String get viewfinderTimerCancelHint => 'Toca el disparador para cancelar';

  @override
  String get settingsGridTitle => 'Cuadrícula';

  @override
  String get settingsGridSubtitle =>
      'Muestra líneas de tercios sobre el visor para ayudarte a encuadrar. Nunca se guardan en la foto.';

  @override
  String get viewfinderSettingsTooltip => 'Ajustes';

  @override
  String get viewfinderCapturing => 'Capturando…';

  @override
  String get viewfinderCameraError => 'No se ha podido abrir la cámara.';

  @override
  String get viewfinderCaptureError => 'No se ha podido hacer la foto.';

  @override
  String get viewfinderLegendNoiseTooltip =>
      'Ruido: lo fuerte que está el sitio';

  @override
  String get viewfinderLegendLightTooltip => 'Luz: iluminada o en sombra';

  @override
  String get viewfinderLegendMotionTooltip =>
      'Movimiento: cuánto se sacude el teléfono';

  @override
  String get viewfinderLegendNoiseBody =>
      'El ruido es lo fuerte que está el sitio. Cuanto más alto, más se rompe la foto.';

  @override
  String get viewfinderLegendLightBody =>
      'La luz es si la escena está iluminada o en sombra. Cuanto más oscura, más efecto tiene.';

  @override
  String get viewfinderLegendMotionBody =>
      'El movimiento es cuánto se está sacudiendo el teléfono. Cuanto más se mueve, más se rompe la foto.';

  @override
  String get viewfinderTipDismiss => 'Cerrar el consejo';

  @override
  String get levelNoise => 'Ruido';

  @override
  String get levelLight => 'Luz';

  @override
  String get levelMotion => 'Movimiento';

  @override
  String get stylesTitle => 'Estilos';

  @override
  String get stylesSelected => 'Seleccionado';

  @override
  String get resultTitle => 'Foto';

  @override
  String resultNoiseLabel(int db) {
    return 'Ruido: unos $db dB (aproximado)';
  }

  @override
  String resultLightLabel(String level) {
    return 'Luz: $level';
  }

  @override
  String resultMotionLabel(String level) {
    return 'Movimiento: $level';
  }

  @override
  String get resultLevelLow => 'baja';

  @override
  String get resultLevelMedium => 'media';

  @override
  String get resultLevelHigh => 'alta';

  @override
  String get resultLevelLowMasculine => 'bajo';

  @override
  String get resultLevelMediumMasculine => 'medio';

  @override
  String get resultLevelHighMasculine => 'alto';

  @override
  String get resultStyleLabel => 'Estilo';

  @override
  String resultStyleSemantics(String name) {
    return 'Estilo $name';
  }

  @override
  String get resultFormatLabel => 'Formato';

  @override
  String get resultFormatOriginal => 'Original';

  @override
  String get resultFormatSquare => 'Cuadrado 1:1';

  @override
  String get resultFormatPortrait => 'Vertical 4:5';

  @override
  String get resultFormatStory => 'Historia 9:16';

  @override
  String get resultLayoutLabel => 'Composición';

  @override
  String get resultLayoutFull => 'Completa';

  @override
  String get resultLayoutSoundStrip => 'Banda de sonido';

  @override
  String get resultLayoutPoster => 'Póster';

  @override
  String get resultShowProcessedTooltip => 'Mostrar la foto procesada';

  @override
  String get resultCompareTooltip =>
      'Comparar con el original (o mantén pulsada la foto)';

  @override
  String get resultSave => 'Guardar';

  @override
  String get burstSaveAll => 'Guardar todas';

  @override
  String get burstAction => 'Ráfaga';

  @override
  String burstFrameLabel(int index, int total) {
    return 'Foto $index de $total';
  }

  @override
  String get burstFramesLabel => 'Ráfaga';

  @override
  String get burstTaking => 'Haciendo una ráfaga…';

  @override
  String burstTakingCount(int shot, int total) {
    return 'Haciendo la foto $shot de $total…';
  }

  @override
  String get burstSaving => 'Guardando…';

  @override
  String burstHint(int count) {
    return 'Mantén el disparador para una ráfaga de $count.';
  }

  @override
  String get burstCaptureIncomplete =>
      'No se han podido hacer todas las fotos.';

  @override
  String burstSaved(int saved) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '$saved fotos guardadas.',
      one: '1 foto guardada.',
    );
    return '$_temp0';
  }

  @override
  String burstSaveFailed(int saved, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: 'Se guardaron $saved de $total',
      one: 'Se guardó $saved de $total',
    );
    return '$_temp0. Toca Guardar todas para reintentar las demás.';
  }

  @override
  String get resultShare => 'Compartir';

  @override
  String get resultRetake => 'Repetir';

  @override
  String get resultSaved => 'Foto guardada en la galería.';

  @override
  String get resultShared => 'Compartido.';

  @override
  String get resultSaveFailed => 'No se ha podido guardar la foto.';

  @override
  String get resultShareFailed => 'No se ha podido compartir la foto.';

  @override
  String get settingsTitle => 'Ajustes';

  @override
  String get settingsCameraSectionTitle => 'Cámara';

  @override
  String get settingsTroubleshootingTitle => 'Solución de problemas';

  @override
  String get settingsWatermarkTitle => 'Marca de agua';

  @override
  String get settingsWatermarkSubtitle =>
      'Añade una firma discreta «sonoglitch» a la foto exportada.';

  @override
  String get settingsDiagnosticsTitle => 'Diagnóstico';

  @override
  String get settingsDiagnosticsSubtitle =>
      'Muestra el panel en pantalla con los valores medidos.';

  @override
  String get settingsMomentKeepArmedTitle => 'Disparo auto: seguir esperando';

  @override
  String get settingsMomentKeepArmedSubtitle =>
      'Sigue esperando después de cada foto, para pillar también el siguiente pico.';

  @override
  String get settingsTipsTitle => 'Mostrar los consejos otra vez';

  @override
  String get settingsTipsSubtitle =>
      'Vuelve a mostrar el consejo que explica los tres controles.';

  @override
  String get settingsTipsReset =>
      'El consejo se mostrará otra vez en la pantalla de la cámara.';

  @override
  String get settingsExportReportTitle => 'Exportar informe de diagnóstico';

  @override
  String get settingsExportReportSubtitle =>
      'Comparte un informe JSON y el archivo de registro.';

  @override
  String get settingsAboutTitle => 'Acerca de';

  @override
  String settingsVersion(String version) {
    return 'Versión $version';
  }

  @override
  String settingsLicense(String license) {
    return 'Licencia: $license';
  }

  @override
  String get settingsPrivacyTitle => 'Privacidad';

  @override
  String get settingsPrivacyBody =>
      'Todo ocurre en el teléfono. Sin cuentas, sin servidores, sin analíticas. El micrófono solo se lee para saber el nivel de volumen: no se guarda ni se envía ningún audio.';

  @override
  String get settingsSupportTitle => 'Apoya el proyecto';

  @override
  String get debugCopyReport => 'Copiar informe';

  @override
  String get debugShareLogs => 'Compartir registros';

  @override
  String get debugReportCopied => 'Informe copiado al portapapeles.';

  @override
  String get debugShareFailed => 'No se han podido compartir los registros.';

  @override
  String get debugAuto => 'Auto';

  @override
  String get debugManual => 'Manual';

  @override
  String get commonClose => 'Cerrar';

  @override
  String get settingsQualityTitle => 'Calidad de foto';

  @override
  String get settingsQualitySubtitle =>
      'Estándar: hasta 2048 px. Alta: hasta 4096 px. Máxima: tamaño original, hasta 24 MP. Los límites del dispositivo pueden reducir el tamaño. PNG conserva los píxeles exportados.';

  @override
  String get qualityStandard => 'Estándar';

  @override
  String get qualityHigh => 'Alta';

  @override
  String get qualityMaximum => 'Máxima';

  @override
  String get settingsFileTypeTitle => 'Tipo de archivo';

  @override
  String get settingsFileTypeSubtitle =>
      'El PNG no tiene pérdidas y conserva cada píxel exportado. El JPEG pesa menos y lo codifica el teléfono con calidad 95.';

  @override
  String get fileTypePng => 'PNG (sin pérdidas)';

  @override
  String get fileTypeJpeg => 'JPEG (alta calidad)';

  @override
  String processingMegapixels(String megapixels) {
    return 'Procesando $megapixels MP…';
  }

  @override
  String get settingsIntensityTitle => 'Intensidad';

  @override
  String get settingsIntensitySubtitle =>
      'Cuánto influyen el ruido y el movimiento en tus fotos. La luz no se ve afectada.';

  @override
  String get intensitySubtle => 'Sutil';

  @override
  String get intensityNormal => 'Normal';

  @override
  String get intensityExtreme => 'Extrema';

  @override
  String get sensorResponseTitle => 'Respuesta de los sensores';

  @override
  String get sensorResponseSubtitle =>
      'Con qué rapidez el efecto sigue lo que pasa a tu alrededor. No cambia la fuerza del efecto.';

  @override
  String get sensorResponseFast => 'Rápida';

  @override
  String get sensorResponseNormal => 'Normal';

  @override
  String get sensorResponseSlow => 'Lenta';

  @override
  String viewfinderStyleButton(String name) {
    return 'Estilo: $name. Toca para elegir';
  }

  @override
  String get viewfinderPrevStyle => 'Estilo anterior';

  @override
  String get viewfinderNextStyle => 'Estilo siguiente';

  @override
  String get viewfinderMetersTooltip =>
      'Sonido, luz y movimiento en directo. Toca para ayuda';

  @override
  String get viewfinderHint =>
      'El sonido, la luz y el movimiento deforman la imagen. Desliza para cambiar de estilo.';

  @override
  String get helpTitle => 'Cómo funciona';

  @override
  String get helpOpen => 'Cómo funciona';

  @override
  String get helpSwipe =>
      'Desliza sobre la imagen, o usa las flechas, para cambiar de estilo.';

  @override
  String get helpAutoShot =>
      'El disparo auto espera y hace la foto solo con un ruido fuerte o un movimiento brusco.';

  @override
  String get styleSheetRandom => 'Al azar';

  @override
  String get styleSheetMatch => 'Según el lugar';

  @override
  String get styleDescStatic => 'Bandas y desgarros digitales';

  @override
  String get styleDescTape => 'VHS gastado: temblor, líneas y grano';

  @override
  String get styleDescPhosphor => 'Pantalla CRT antigua con estelas verdes';

  @override
  String get styleDescRipple => 'El sonido se extiende como ondas en el agua';

  @override
  String get styleDescThermal => 'Colores y curvas de cámara térmica';

  @override
  String get styleDescChladni =>
      'La arena dibuja las líneas de una placa que vibra';

  @override
  String get styleDescBleed =>
      'La tinta y el color se escurren desde los bordes';

  @override
  String get styleDescPrism => 'Deformación fluida que separa colores';

  @override
  String get styleDescMosaic => 'La foto rehecha con teselas de cristal';

  @override
  String get styleDescKaleido => 'Cuñas de espejo que forman un mandala';

  @override
  String get resultLayoutHintFull => 'Solo la foto.';

  @override
  String get resultLayoutHintSoundStrip =>
      'Añade una banda con el sonido, la luz y el movimiento.';

  @override
  String get resultLayoutHintPoster => 'Un marco con el estilo y las lecturas.';

  @override
  String get processingLabel => 'Procesando';

  @override
  String get resultReadingsLabel => 'Lecturas';

  @override
  String get resultReadingsFull => 'Completas';

  @override
  String get resultReadingsNumbers => 'Solo números';

  @override
  String get resultReadingsHidden => 'Ocultas';

  @override
  String get resultReadingsHintFull => 'Números, escalas y espectro.';

  @override
  String get resultReadingsHintNumbers => 'Solo los números y sus etiquetas.';

  @override
  String get resultReadingsHintHidden =>
      'Sin lecturas. El ID de la foto se queda.';

  @override
  String get viewfinderImportTooltip => 'Importar una foto de la galería';

  @override
  String get importTitle => 'Importar foto';

  @override
  String get importPreviewLabel =>
      'Vista previa de la foto importada con el efecto';

  @override
  String get importPreviewFailed =>
      'No se pudo mostrar la vista previa del efecto.';

  @override
  String get importPreviewRetry => 'Reintentar';

  @override
  String get importHint =>
      'La luz parte del brillo de la foto. El ruido y el movimiento parten de cero.';

  @override
  String importLevelValue(int percent) {
    return '$percent %';
  }

  @override
  String get importApply => 'Aplicar';

  @override
  String get importAdjust => 'Ajustar';

  @override
  String get importFailed => 'No se pudo abrir esa foto.';

  @override
  String get onboardingDemo => 'Probar una demo';

  @override
  String get onboardingDemoHint =>
      'Muestra el efecto en una foto de ejemplo. No hace falta ningún permiso.';

  @override
  String get demoTitle => 'Demo';

  @override
  String get demoSimulatedLabel => 'Demo: sonido, luz y movimiento simulados';

  @override
  String get demoPreviewLabel => 'Foto de ejemplo con el efecto';

  @override
  String get demoPresetsLabel => 'Un control cada vez';

  @override
  String get demoTogether => 'Juntos';

  @override
  String get demoTogetherBody =>
      'Los tres controles cambian solos, como un lugar que no deja de cambiar.';

  @override
  String get demoUseCamera => 'Usar la cámara';

  @override
  String get demoFailed => 'No se pudo dibujar la demo.';

  @override
  String get viewfinderPreviewLabel => 'Vista previa de la cámara';

  @override
  String get resultPhotoLabel => 'Foto con el efecto';

  @override
  String get resultOriginalPhotoLabel => 'Foto original, sin el efecto';
}
