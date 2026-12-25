import assert from 'node:assert/strict';
import test from 'node:test';
import {
  MAPILLARY_ATTRIBUTION,
  clearMapillaryValidationCache,
  evaluateParkingMapillaryEvidence,
  parseMapillaryTimestampMs,
  validateParkingReportWithMapillary,
} from '../server/mapillaryValidator.mjs';

const DAY_MS = 24 * 60 * 60 * 1000;

test('parseMapillaryTimestampMs handles epoch ms, epoch sec, and Mapillary ISO +0000 strings', () => {
  assert.equal(parseMapillaryTimestampMs(1792180634827), 1792180634827);
  assert.equal(parseMapillaryTimestampMs(1700000000), 1700000000000);
  const isoMs = parseMapillaryTimestampMs('2025-11-12T12:45:46+0000');
  assert.equal(new Date(isoMs).toISOString().slice(0, 10), '2025-11-12');
  assert.equal(parseMapillaryTimestampMs(null), 0);
});

test('asymmetric date logic: pre-report imagery without sign NEVER auto-rejects', () => {
  const reportedAtMs = Date.parse('2026-10-01T12:00:00Z');
  const olderPhotoMs = reportedAtMs - 90 * DAY_MS;

  const res = evaluateParkingMapillaryEvidence({
    lat: -34.6037,
    lng: -58.3816,
    category: 'no_parking',
    reportedAtMs,
    radiusMeters: 45,
    features: [],
    images: [
      {
        id: '111',
        captured_at: olderPhotoMs,
        compass_angle: 90,
        is_pano: true,
        thumb_1024_url: 'https://scontent.fbcdn.net/test.jpg',
        geometry: { type: 'Point', coordinates: [-58.3815, -34.6037] },
      },
    ],
  });

  assert.equal(res.verdict, 'stale_imagery_do_not_reject');
  assert.equal(res.canAutoReject, false);
  assert.equal(res.hasPostReportImage, false);
  assert.equal(res.images.length, 1);
  assert.equal(res.images[0].relationToReport, 'pre_report');
  assert.equal(res.attribution.license, MAPILLARY_ATTRIBUTION.license);
});

test('asymmetric date logic: post-report imagery without matching sign flags manual review', () => {
  const reportedAtMs = Date.parse('2026-09-01T12:00:00Z');
  const newerPhotoMs = reportedAtMs + 15 * DAY_MS;

  const res = evaluateParkingMapillaryEvidence({
    lat: -34.6037,
    lng: -58.3816,
    category: 'no_parking',
    reportedAtMs,
    radiusMeters: 45,
    features: [],
    images: [
      {
        id: '222',
        captured_at: newerPhotoMs,
        compass_angle: 0,
        is_pano: false,
        thumb_1024_url: 'https://scontent.fbcdn.net/newer.jpg',
        geometry: { type: 'Point', coordinates: [-58.3816, -34.6038] },
      },
    ],
  });

  assert.equal(res.verdict, 'manual_review_post_report');
  assert.equal(res.hasPostReportImage, true);
  assert.equal(res.canAutoReject, false);
  assert.equal(res.images[0].relationToReport, 'post_report');
  assert.equal(res.images[0].facingTarget, true);
  assert.match(res.images[0].viewerUrl, /pKey=222/);
});

test('matching Mapillary sign corroborates no_parking report with high confidence when fresh & close', () => {
  const reportedAtMs = Date.parse('2026-10-10T12:00:00Z');
  const res = evaluateParkingMapillaryEvidence({
    lat: -34.6037,
    lng: -58.3816,
    category: 'no_parking',
    reportedAtMs,
    radiusMeters: 45,
    features: [
      {
        id: 'f1',
        object_value: 'regulatory--no-parking--g5',
        aligned_direction: 180,
        first_seen_at: '2026-08-01T10:00:00+0000',
        last_seen_at: '2026-10-15T10:00:00+0000',
        geometry: { type: 'Point', coordinates: [-58.38165, -34.60375] },
      },
    ],
    images: [],
  });

  assert.equal(res.verdict, 'corroborated');
  assert.equal(res.confidence, 'high');
  assert.equal(res.matchingSignsCount, 1);
  assert.equal(res.matchingSigns[0].isPostReport, true);
});

test('allowed_change report flags conflict_post_report when Mapillary detects no-parking AFTER report date', () => {
  const reportedAtMs = Date.parse('2026-08-01T12:00:00Z');
  const res = evaluateParkingMapillaryEvidence({
    lat: -34.6037,
    lng: -58.3816,
    category: 'allowed_change',
    reportedAtMs,
    radiusMeters: 45,
    features: [
      {
        id: 'f2',
        object_value: 'regulatory--no-parking--g1',
        first_seen_at: '2026-09-10T10:00:00+0000',
        last_seen_at: '2026-09-10T10:00:00+0000',
        geometry: { type: 'Point', coordinates: [-58.3816, -34.60372] },
      },
    ],
    images: [],
  });

  assert.equal(res.verdict, 'conflict_post_report');
  assert.equal(res.canAutoReject, false);
  assert.equal(res.conflictingSignsCount, 1);
});

test('validateParkingReportWithMapillary deduplicates concurrent calls and serves cached lookups', async () => {
  clearMapillaryValidationCache();
  let calls = 0;
  const fakeFetch = async (url) => {
    calls += 1;
    await new Promise((r) => setTimeout(r, 10));
    if (String(url).includes('/map_features')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({
          data: [
            {
              id: 'feat-1',
              object_value: 'regulatory--no-stopping--g2',
              first_seen_at: '2026-09-01T10:00:00+0000',
              last_seen_at: '2026-10-01T10:00:00+0000',
              geometry: { type: 'Point', coordinates: [-58.3816, -34.6037] },
            },
          ],
        }),
      };
    }
    return {
      ok: true,
      status: 200,
      json: async () => ({
        data: [
          {
            id: 'img-1',
            captured_at: Date.parse('2026-10-01T10:00:00Z'),
            compass_angle: 180,
            is_pano: true,
            thumb_1024_url: 'https://scontent.fbcdn.net/img-1.jpg',
            geometry: { type: 'Point', coordinates: [-58.3816, -34.6037] },
          },
        ],
      }),
    };
  };

  const [a, b] = await Promise.all([
    validateParkingReportWithMapillary({
      lat: -34.6037,
      lng: -58.3816,
      category: 'no_stopping',
      reportedAtMs: Date.parse('2026-09-20T00:00:00Z'),
      token: 'fake-token',
      fetchImpl: fakeFetch,
    }),
    validateParkingReportWithMapillary({
      lat: -34.6037,
      lng: -58.3816,
      category: 'no_stopping',
      reportedAtMs: Date.parse('2026-09-20T00:00:00Z'),
      token: 'fake-token',
      fetchImpl: fakeFetch,
    }),
  ]);

  assert.equal(a.ok, true);
  assert.equal(b.ok, true);
  assert.equal(a.verdict, 'corroborated');
  // Exactly 2 upstream calls total (1 map_features + 1 images) shared across both concurrent requests
  assert.equal(calls, 2);

  // Subsequent lookup with a different reportedAtMs hits the raw cache with 0 extra fetches
  const c = await validateParkingReportWithMapillary({
    lat: -34.6037,
    lng: -58.3816,
    category: 'no_stopping',
    reportedAtMs: Date.parse('2026-11-15T00:00:00Z'),
    token: 'fake-token',
    fetchImpl: fakeFetch,
  });
  assert.equal(c.ok, true);
  assert.equal(c.cached, true);
  assert.equal(calls, 2);
});
