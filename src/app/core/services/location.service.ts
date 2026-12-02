import { Injectable } from '@angular/core';
import { Observable, of } from 'rxjs';
import { BOSNIA_PRESET_CITIES } from '../constants/bosnia-preset-cities.constants';
import { Location } from '../models/location.model';

const STORAGE_KEY = 'vaktija_selected_location';
const DEFAULT_LOCATION = BOSNIA_PRESET_CITIES.find((city) => city.vaktijaId === 77)!;

@Injectable({ providedIn: 'root' })
export class LocationService {
  citySlug(location: Location): string {
    return location.name.normalize('NFD').replace(/[\u0300-\u036f]/g, '')
      .toLowerCase().replace(/đ/g, 'dj').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  }

  getLocationBySlug(slug: string): Location | undefined {
    return BOSNIA_PRESET_CITIES.find((city) => this.citySlug(city) === slug);
  }

  getLocations(): Observable<Location[]> {
    return of([...BOSNIA_PRESET_CITIES]);
  }

  getSelectedLocation(): Location {
    try {
      const stored = localStorage.getItem(STORAGE_KEY);
      if (stored) {
        const parsed = JSON.parse(stored) as Location;
        if (parsed.name && typeof parsed.lat === 'number' && typeof parsed.lng === 'number') {
          // Re-resolve named presets so saved cities receive coordinate corrections.
          // Custom coordinates without a preset identity stay as entered.
          const preset = BOSNIA_PRESET_CITIES.find((city) =>
            parsed.vaktijaId === undefined
              ? city.name === parsed.name
              : city.vaktijaId === parsed.vaktijaId && city.name === parsed.name,
          );
          if (preset) return preset;
          return parsed;
        }
      }
    } catch {
      /* corrupted storage */
    }
    return DEFAULT_LOCATION;
  }

  setSelectedLocation(location: Location): void {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(location));
  }
}
