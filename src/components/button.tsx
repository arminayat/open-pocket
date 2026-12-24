import type { ComponentProps } from 'react';
import { Button as HeroButton } from 'heroui-native';

/** A button's height is fixed, so a label that iOS shows too large for it shrinks until it fits, instead of being cut off. */
function Label({ className = '', ...props }: ComponentProps<typeof HeroButton.Label>) {
  return <HeroButton.Label numberOfLines={1} adjustsFontSizeToFit minimumFontScale={0.4} maxFontSizeMultiplier={2} className={`shrink ${className}`} {...props} />;
}

/** HeroUI's button, readable at every text size. Use it instead of HeroUI's own. */
export function Button({ children, ...props }: ComponentProps<typeof HeroButton>) {
  return <HeroButton {...props}>{typeof children === 'string' ? <Label>{children}</Label> : children}</HeroButton>;
}

Button.Label = Label;
