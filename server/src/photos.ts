/** Path of a user's profile picture, or null when they haven't set one. Relative to the API. */
export const photoPath = (userId: string, version: number | null | undefined) => (version ? `/photos/${userId}?v=${version}` : null);
