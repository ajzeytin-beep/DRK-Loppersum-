// Zentrale Einstellungen des Sani-Trainers.
// Für die Online-Auswertung im Ausbilder-Bereich Supabase-URL und Anon-Key eintragen
// (siehe README.md, Abschnitt „Ausbilder-Auswertung einrichten“).
export const CONFIG = {
  appName: "Sani-Trainer",
  orgName: "DRK OV Loppersum",
  // Öffentliche Adresse der App (für Einladungstext und QR-Code)
  appUrl: "https://ajzeytin-beep.github.io/DRK-Loppersum-/",

  supabaseUrl: "https://jvflxckjapolxueicaib.supabase.co",
  supabaseAnonKey: "sb_publishable_CVgIZwVmTOzZQyrvXimp3Q_IvUd5T4x",

  // Ab diesem Anteil sicher beantworteter Fragen wird die nächste Stufe freigeschaltet.
  unlockThreshold: 0.8,
  // Stufe „Einsatzpraxis“: alle vier Stufen zu diesem Anteil sicher UND Prüfungssimulation bestanden
  expertThreshold: 0.9,
  // Anzahl Fragen pro Lerneinheit
  sessionSize: 10,
  // Prüfungssimulation (an eure Lehrgangsprüfung anpassen)
  exam: { questions: 30, minutes: 30, passPercent: 75 },
  // Wiederholungsabstände (Karteikasten) in Tagen je Fach
  leitnerDays: [0, 1, 2, 4, 7, 14, 30],
};
