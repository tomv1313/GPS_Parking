import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');

test('P2: firebase-blueprint.json stays aligned with firestore.rules collections and enums', () => {
  const blueprint = JSON.parse(fs.readFileSync(path.join(ROOT, 'firebase-blueprint.json'), 'utf8'));
  assert.ok(blueprint.entities.UserPreferences, 'UserPreferences entity missing from firebase-blueprint.json');
  assert.ok(blueprint.firestore['/userPreferences/{userId}'], '/userPreferences/{userId} missing from firebase-blueprint.json');
  assert.match(blueprint.entities.ParkingSession.properties.stayHours.description, /72/);
  assert.match(blueprint.entities.SignReport.properties.category.pattern, /yellow_curb/);
  assert.match(blueprint.entities.SignReport.properties.category.pattern, /reserved_5m/);
  assert.match(blueprint.entities.SignReport.properties.schedule.pattern, /weekdays_8_20/);
  assert.match(blueprint.entities.SignReport.properties.schedule.pattern, /weekdays_7_19/);
});

test('P2: Web CSS enforces >=44px minimum touch targets on buttons, chips, tabs and choice cards', () => {
  const css = fs.readFileSync(path.join(ROOT, 'src/styles/app.css'), 'utf8');
  assert.match(css, /\.btn\s*\{[^}]*min-height:\s*44px;/s);
  assert.match(css, /\.btn\.chip\s*\{[^}]*min-height:\s*44px;/s);
  assert.match(css, /\.quick-tool-btn\s*\{[^}]*min-height:\s*44px;/s);
  assert.match(css, /\.settings-tab-btn\s*\{[^}]*min-height:\s*44px;/s);
  assert.match(css, /\.choice-card\s*\{[^}]*min-height:\s*44px;/s);
});

test('P2: Web layer detail cards are localized in ES/EN/PT and top-bar/modal inputs carry aria-labels', () => {
  const app = fs.readFileSync(path.join(ROOT, 'src/App.tsx'), 'utf8');
  assert.match(app, /Vehicle Theft Risk Zone/);
  assert.match(app, /Flood Risk Zone/);
  assert.match(app, /Live Road Closure/);
  assert.match(app, /Green Recycling Container/);
  assert.match(app, /Fixed Traffic Enforcement Camera/);
  assert.match(app, /Large Street Tree Canopy/);
  assert.match(app, /Official GCBA Impound Lot/);
  assert.match(app, /aria-label=\{t\(lang, 'searchPlaceholder'\)\}/);
  assert.match(app, /aria-label=\{t\(lang, 'timeStayDuration'\)\}/);
  assert.match(app, /Reminder lead time in minutes/);

  const reportModal = fs.readFileSync(path.join(ROOT, 'src/components/ReportModal.tsx'), 'utf8');
  assert.match(reportModal, /aria-label=\{t\(lang, 'reportCategoryLabel'\)\}/);
  assert.match(reportModal, /aria-label=\{t\(lang, 'reportStreetLabel'\)\}/);
  assert.match(reportModal, /aria-label=\{t\(lang, 'reportNoteLabel'\)\}/);

  const settingsModal = fs.readFileSync(path.join(ROOT, 'src/components/SettingsModal.tsx'), 'utf8');
  assert.match(settingsModal, /aria-label=\{t\(lang, 'alarmVolumeTitle'\)\}/);
  assert.match(settingsModal, /aria-label=\{t\(lang, 'ttsVoiceTitle'\)\}/);
  assert.match(settingsModal, /aria-label=\{t\(lang, 'nightQuietFromLabel'\)\}/);
});

test('P2: package.json pins @baquia/kit to immutable v1.4.2 tag', () => {
  const pkg = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
  assert.match(pkg.dependencies['@baquia/kit'], /refs\/tags\/v1\.4\.2\.tar\.gz$/);
});
