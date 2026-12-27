export const executeRequest: (requestJson: string) => Promise<string>;
export const dohLookup: (requestJson: string) => Promise<string>;
export const isAvailable: () => boolean;
