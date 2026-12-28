export interface StreetInspectLink {
  id: 'streetview' | 'mapillary' | 'kartaview' | 'satellite' | 'mapaba';
  label: string;
  title: string;
  href: string;
}

/**
 * Build zero-cost deep links to street-level imagery and aerial/official CABA viewers
 * at the exact clicked/selected coordinate.
 */
export function buildStreetInspectLinks(lat: number, lng: number): StreetInspectLink[] {
  const latStr = lat.toFixed(6);
  const lngStr = lng.toFixed(6);

  return [
    {
      id: 'streetview',
      label: 'Street View',
      title: 'Abrir panorama 360° en Google Street View',
      href: `https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=${latStr},${lngStr}`,
    },
    {
      id: 'mapillary',
      label: 'Mapillary',
      title: 'Ver fotos callejeras abiertas en Mapillary (CC BY-SA 4.0)',
      href: `https://www.mapillary.com/app/?lat=${latStr}&lng=${lngStr}&z=19&focus=photo`,
    },
    {
      id: 'kartaview',
      label: 'KartaView',
      title: 'Ver fotos callejeras en KartaView (CC BY-SA)',
      href: `https://kartaview.org/map/@${latStr},${lngStr},18z`,
    },
    {
      id: 'satellite',
      label: 'Satélite',
      title: 'Ver vista aérea satelital en Google Maps (dársenas, plazas y entradas)',
      href: `https://www.google.com/maps/@${latStr},${lngStr},19z/data=!3m1!1e3`,
    },
    {
      id: 'mapaba',
      label: 'Mapa BA',
      title: 'Abrir ubicación en Mapa Interactivo de Buenos Aires (GCBA)',
      href: `https://mapa.buenosaires.gob.ar/mapas/?lat=${latStr}&lng=${lngStr}&zl=18&modo=transporte`,
    },
  ];
}
