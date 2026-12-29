pub fn add(a: u32, b: u32) -> u32 {
    a + b
}

/// Doubles.
pub fn double(a: u32) -> u32 {
    a * 2
}

#[cfg(test)]
mod tests {
    #[test]
    fn adds() {
        assert_eq!(super::add(1, 2), 3);
    }
}
// note
